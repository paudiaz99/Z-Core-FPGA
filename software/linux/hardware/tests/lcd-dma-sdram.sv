`timescale 1ns/1ps
module lcd_dma_sdram_tb;
    reg clk=0; always #10 clk=~clk;
    reg rst=1,start=0,abort=0;
    reg [25:0] source;
    reg [31:0] pitch;
    reg [15:0] width,height;
    reg [2:0] format;
    reg palette_write=0;
    reg [7:0] palette_index;
    reg [15:0] palette_color;
    wire busy,error,fatal,req,push,ready,stream_busy;
    wire [31:0] frames,read_bytes,data,pixels,bytes_sent,source_hash;
    wire [25:0] addr;
    wire [1:0] len,kind;
    wire ack,done,herror,hbusy,hfault;
    wire [127:0] rdata;
    wire [7:0] lcd_data,level;
    wire lcd_wr,lcd_rs;
    reg throttle=0;
    wire queue_ready;
    assign ready=queue_ready && !throttle;
    z_core_lcd_dma dut(.clk(clk),.rst(rst),.start(start),.abort(abort),
        .source(source),.pitch(pitch),.width(width),.height(height),.format(format),
        .palette_write(palette_write),.palette_index(palette_index),.palette_color(palette_color),
        .busy(busy),.error(error),.fatal(fatal),.frames(frames),.read_bytes(read_bytes),.source_hash(source_hash),
        .h_req(req),.h_addr(addr),.h_lenm1(len),.h_ack(ack),.h_done(done),
        .h_error(herror),.h_busy(hbusy),.h_fault(hfault),.h_rdata(rdata),
        .push(push),.kind(kind),.data(data),.pixels(pixels),.ready(ready),.stream_busy(stream_busy));
    z_core_lcd_stream #(.FIFO_DEPTH(8)) stream(.clk(clk),.rst(rst),.enable(1'b1),
        .push(push && !throttle),.kind(kind),.data(data),.pixels(pixels),
        .ready(queue_ready),.busy(stream_busy),.level(level),.bytes_sent(bytes_sent),
        .lcd_data(lcd_data),.lcd_rs(lcd_rs),.lcd_wr(lcd_wr));
    reg [7:0] memory [0:262143];
    reg [7:0] expected [0:153599];
    reg checking=0, wr_old=1, rs_old;
    integer nbytes=0,nexpect=0, requests=0;
    integer delay_count=0,phase=0,k,j,row,px,bpp,a,words,base,extent;
    reg armed=1;
    reg [25:0] saved_addr;
    reg [1:0] saved_len;
    reg inject_error=0;
    wire dram_clk,backend_n;
    wire [12:0] da; wire [1:0] ba; wire casn,cke,csn,ldqm,rasn,udqm,wen;
    wire [15:0] dq;
    wire cr,ca,cd,ce;wire [25:0] caddr;wire [1:0] clen;wire [127:0] cdata;
    reg [25:0] awaddr=0,araddr=0;
    reg awvalid=0,wvalid=0,arvalid=0;
    reg [31:0] wdata=0;
    wire awready,wready,bvalid,arready,rvalid;
    wire [31:0] cpu_rdata;wire [1:0] bresp,rresp;
    wire [4:0] debug_state;
    integer cpu_transactions=0;
    reg cpu_run=0;
    bst_cdc cdc(.clk_s(clk),.rst_s_n(!rst),.clk_m(dram_clk),.rst_m_n(backend_n),.rst_epoch_n(backend_n),
        .h_req(req),.h_we(1'b0),.h_lenm1(len),.h_addr(addr),.h_wdata(128'b0),
        .h_ack(ack),.h_done(done),.h_rdata(rdata),.h_error(herror),.h_busy(hbusy),.h_fault(hfault),
        .c_req(cr),.c_we(),.c_lenm1(clen),.c_addr(caddr),.c_wdata(),
        .c_ack(ca),.c_rdata(cdata),.c_done(cd),.c_error(ce));
    sdram_axi_top_stream16 dram(.clk_50mhz(clk),.rst_n(!rst),
        .s_axi_awaddr(awaddr),.s_axi_awvalid(awvalid),.s_axi_awready(awready),
        .s_axi_wdata(wdata),.s_axi_wstrb(4'hf),.s_axi_wvalid(wvalid),.s_axi_wready(wready),
        .s_axi_bresp(bresp),.s_axi_bvalid(bvalid),.s_axi_bready(1'b1),
        .s_axi_araddr(araddr),.s_axi_arvalid(arvalid),.s_axi_arready(arready),
        .s_axi_rdata(cpu_rdata),.s_axi_rresp(rresp),.s_axi_rvalid(rvalid),.s_axi_rready(1'b1),
        .DRAM_ADDR(da),.DRAM_BA(ba),.DRAM_CAS_N(casn),.DRAM_CKE(cke),.DRAM_CLK(chip_clk),
        .DRAM_CS_N(csn),.DRAM_DQ(dq),.DRAM_LDQM(ldqm),.DRAM_RAS_N(rasn),.DRAM_UDQM(udqm),.DRAM_WE_N(wen),
        .bst_req(cr),.bst_we(1'b0),.bst_lenm1(clen),.bst_addr(caddr),.bst_wdata(128'b0),
        .bst_ack(ca),.bst_rdata(cdata),.bst_done(cd),.bst_error(ce),
        .debug_state(debug_state),.debug_busy(),.debug_wr_full(),.debug_rd_empty(),
        .debug_wr_count(),.debug_rd_count(),.debug_error(),.bst_state_dbg(),.bst_group_cnt(),
        .backend_rst_n(backend_n),.clk_sdram(dram_clk));
    wire chip_clk;
    sdram_chip chip(.clk(chip_clk),.cke(cke),.cs_n(csn),.ras_n(rasn),.cas_n(casn),.we_n(wen),
        .sa(da),.ba(ba),.dq(dq),.dqm({udqm,ldqm}));
    always @(posedge clk) begin
        wr_old<=lcd_wr;
        throttle<=($urandom_range(0,7)==0);
        if(req && ack) requests<=requests+1;
        if(done && !herror) begin
            for(integer bi=0;bi<16;bi=bi+1) if(bi<4*(len+1) && rdata[bi*8+:8]!==memory[addr+bi])
                $fatal(1,"DMA SDRAM read mismatch addr=%h byte=%d got=%h expected=%h at fmt=%d rowleft=%d",addr,bi,rdata[bi*8+:8],memory[addr+bi],format,dut.rows);
        end
        if(!rst && lcd_wr && !wr_old && checking) begin
            if(!lcd_rs || nbytes>=nexpect || lcd_data!==expected[nbytes])
                $fatal(1,"SDRAM pixel mismatch fmt=%d byte=%d got=%h expected=%h palette0=%h palette255=%h",format,nbytes,lcd_data,expected[nbytes],dut.palette[0],dut.palette[255]);
            nbytes=nbytes+1;
        end
    end
    // CPU keeps issuing separate reads and writes throughout every frame.
    initial begin
        wait(cpu_run);
        forever begin
            @(negedge clk);awaddr=26'h40000;wdata=32'hade00000+cpu_transactions;
            fork
                begin awvalid=1; do @(posedge clk);while(!awready);@(negedge clk);awvalid=0;end
                begin wvalid=1; do @(posedge clk);while(!wready);@(negedge clk);wvalid=0;end
            join
            wait(bvalid);if(bresp!==0)$fatal(1,"CPU write response");
            @(negedge clk);araddr=26'h40000;arvalid=1;
            do @(posedge clk);while(!arready);@(negedge clk);arvalid=0;
            wait(rvalid);if(rresp!==0 || cpu_rdata!==wdata)$fatal(1,"CPU data corrupted %h/%h",cpu_rdata,wdata);
            cpu_transactions=cpu_transactions+1;
            repeat(8)@(negedge clk);
        end
    end
    function [15:0] convert;
        input [15:0] p; input integer fmt;
        begin case(fmt)
            1:convert={p[7:5],p[7:6],p[4:2],p[4:2],p[1:0],p[1:0],p[1]};
            2:convert=p;
            3:convert={p[4:0],p[9:5],p[9],p[14:10]};
            4:convert=(p[7:0]*257)^16'h59a6;
            default:convert=0;
        endcase end
    endfunction
    reg [15:0] c;
    reg [31:0] expected_hash;
    task configure(input integer f,w,h,p,src);
        begin
            format=f;width=w;height=h;pitch=p;source=src;
            base=src&~3; extent=(src+(h-1)*p+w*((f==2||f==3)?2:1)+3)&~3;
            bpp=(f==2||f==3)?2:1;
            nbytes=0;nexpect=0;expected_hash=32'h811c9dc5;
            for(row=0;row<h;row=row+1) for(px=0;px<w;px=px+1) begin
                a=src+row*p+px*bpp;
                expected_hash={expected_hash[26:0],expected_hash[31:27]} ^ {bpp==2 ? memory[a+1] : 8'b0,memory[a]};
                c=convert({bpp==2 ? memory[a+1] : 8'b0,memory[a]},f);
                expected[nexpect]=c[15:8];expected[nexpect+1]=c[7:0];nexpect=nexpect+2;
            end
        end
    endtask
    task launch;
        begin $display("SDRAM launch fmt=%0d %0dx%0d src=%h at %0t",format,width,height,source,$time); @(negedge clk); start=1; @(negedge clk); start=0; end
    endtask
    task finish_frame;
        integer cycles;
        begin
            cycles=0;
            while(busy && cycles<3000000) begin @(negedge clk);cycles=cycles+1; end
            $display("SDRAM finished fmt=%0d hash=%h CPU pairs=%0d at %0t",format,source_hash,cpu_transactions,$time);
            if(source_hash!==expected_hash) $fatal(1,"source hash mismatch got=%h expected=%h",source_hash,expected_hash);
            if(busy || error || fatal || stream_busy || nbytes!=nexpect)
                $fatal(1,"frame failed busy=%b error=%b fatal=%b bytes=%d/%d",busy,error,fatal,nbytes,nexpect);
        end
    endtask
    initial begin
        for(j=0;j<262144;j=j+1) memory[j]=$urandom;
        #1;for(j=0;j<131072;j=j+1)chip.mem[j]={memory[j*2+1],memory[j*2]};
        repeat(5) @(negedge clk); rst=0;wait(debug_state==6);$display("SDRAM initialized at %0t",$time);cpu_run=1;
        @(negedge clk);
        for(j=0;j<256;j=j+1) begin
            palette_write=1;palette_index=j;palette_color=(j*257)^16'h59a6; @(negedge clk);
        end
        palette_write=0; if(dut.palette[0]!==16'h59a6)$fatal(1,"palette upload clock race"); checking=1;
        // All formats, every source alignment, odd widths and odd pitched rows.
        for(integer f=1;f<=4;f=f+1) begin
            for(integer off=0;off<4;off=off+1) begin
                configure(f,19+off,5,(19+off)*((f==2||f==3)?2:1)+3,2045+off);
                launch();finish_frame();
            end
            configure(f,64,16,64*((f==2||f==3)?2:1),4096);
            launch();finish_frame();
        end
        configure(1,320,240,320,4096);launch();finish_frame();
        configure(3,240,160,480,2050);launch();finish_frame();
        configure(4,320,200,320,8192);launch();finish_frame();
        // Abort after CDC capture but BEFORE delayed ack: must consume response.
        checking=0;configure(2,320,2,640,4096);launch();
        wait(req); @(negedge clk);abort=1;@(negedge clk);abort=0;
        wait(!busy); if(!error || hbusy || stream_busy) $fatal(1,"abort escaped before drain");
        // Abort while pixels are queued and the LCD is physically active.
        configure(1,320,2,320,4096);launch();wait(stream_busy);
        @(negedge clk);abort=1;@(negedge clk);abort=0;
        wait(!busy);if(!error || stream_busy || hbusy) $fatal(1,"LCD abort failed");
        // Invalid geometry never causes a memory request.
        @(negedge clk);width=0;launch();@(negedge clk);
        if(busy || !error) $fatal(1,"invalid geometry accepted");
        if(cpu_transactions<100)$fatal(1,"CPU contention never exercised");
        $display("LCD_DMA_SDRAM_PASS actual controller/CDC/refresh/chip, all formats+hashes, row boundaries, %0d CPU read/write pairs, %0d bursts",cpu_transactions,requests);
        $finish;
    end
    initial begin #400000000;$fatal(1,"SDRAM watchdog dma=%d memory=%d cpu=%d req=%b ack=%b done=%b fault=%b",dut.state,debug_state,cpu_transactions,req,ack,done,hfault);end
endmodule
