`timescale 1ns/1ps
module lcd_dma_tb;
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
    reg ack=0,done=0,herror=0,hbusy=0,hfault=0;
    reg [127:0] rdata=0;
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
    always @(posedge clk) begin
        wr_old<=lcd_wr;
        if(rst) begin phase<=0; hbusy<=0; ack<=0; done<=0; armed<=1; end
        else begin
            throttle<=($urandom_range(0,7)==0);
            ack<=0;done<=0;
            if(!req) armed<=1;
            case(phase)
                0: if(req && armed) begin
                    if(addr[1:0]!=0 || addr<base || addr+4*(len+1)>extent)
                        $fatal(1,"out of source bounds addr=%h len=%d bounds=%h..%h",addr,len,base,extent);
                    requests<=requests+1; saved_addr<=addr; saved_len<=len;
                    hbusy<=1; armed<=0; phase<=1;delay_count<=$urandom_range(3,12);
                end
                1: if(delay_count!=0) delay_count<=delay_count-1;
                    else begin ack<=1;phase<=2;delay_count<=$urandom_range(2,30); end
                2: if(delay_count!=0) delay_count<=delay_count-1;
                    else begin
                        rdata<=0;
                        for(k=0;k<16;k=k+1) if(k<4*(saved_len+1)) rdata[k*8+:8]<=memory[saved_addr+k];
                        done<=1; herror<=inject_error; phase<=3;
                    end
                3: begin hbusy<=0; phase<=0; end
            endcase
            if(lcd_wr && !wr_old && checking) begin
                if(!lcd_rs || nbytes>=nexpect || lcd_data!==expected[nbytes])
                    $fatal(1,"pixel mismatch format=%d byte=%d got=%h expected=%h",format,nbytes,lcd_data,expected[nbytes]);
                nbytes=nbytes+1;
            end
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
        begin @(negedge clk); start=1; @(negedge clk); start=0; end
    endtask
    task finish_frame;
        integer cycles;
        begin
            cycles=0;
            while(busy && cycles<3000000) begin @(negedge clk);cycles=cycles+1; end
            if(source_hash!==expected_hash) $fatal(1,"source hash mismatch got=%h expected=%h",source_hash,expected_hash);
            if(busy || error || fatal || stream_busy || nbytes!=nexpect)
                $fatal(1,"frame failed busy=%b error=%b fatal=%b bytes=%d/%d",busy,error,fatal,nbytes,nexpect);
        end
    endtask
    initial begin
        for(j=0;j<262144;j=j+1) memory[j]=$urandom;
        repeat(5) @(negedge clk); rst=0;
        for(j=0;j<256;j=j+1) begin
            palette_write=1;palette_index=j;palette_color=(j*257)^16'h59a6; @(negedge clk);
        end
        palette_write=0; checking=1;
        // All formats, every source alignment, odd widths and odd pitched rows.
        for(integer f=1;f<=4;f=f+1) begin
            for(integer off=0;off<4;off=off+1) begin
                configure(f,19+off,5,(19+off)*((f==2||f==3)?2:1)+3,2045+off);
                launch();finish_frame();
            end
            configure(f,320,240,320*((f==2||f==3)?2:1),4096);
            launch();finish_frame();
        end
        configure(3,240,160,480,2050);launch();finish_frame();
        configure(4,320,200,320,8192);launch();finish_frame();
        // Abort after CDC capture but BEFORE delayed ack: must consume response.
        checking=0;configure(2,320,2,640,4096);launch();
        wait(phase==1); @(negedge clk);abort=1;@(negedge clk);abort=0;
        wait(!busy); if(!error || hbusy || stream_busy) $fatal(1,"abort escaped before drain");
        // Abort while pixels are queued and the LCD is physically active.
        configure(1,320,2,320,4096);launch();wait(stream_busy);
        @(negedge clk);abort=1;@(negedge clk);abort=0;
        wait(!busy);if(!error || stream_busy || hbusy) $fatal(1,"LCD abort failed");
        // Invalid geometry never causes a memory request.
        @(negedge clk);width=0;launch();@(negedge clk);
        if(busy || !error) $fatal(1,"invalid geometry accepted");
        // Abort before the mailbox can capture any request.
        configure(2,9,1,18,4096);force hbusy=1;launch();
        repeat(4)@(negedge clk);abort=1;@(negedge clk);abort=0;
        repeat(4)@(negedge clk);release hbusy;hbusy=0;wait(!busy);
        if(!error || phase!=0)$fatal(1,"pre-request abort issued memory traffic");
        // Backend-wide cold reset during a captured read; no old response may
        // survive into the first new frame. This resets the source mailbox model
        // and LCD queue together, as the actual backend epoch requires.
        configure(2,9,1,18,4096);launch();wait(phase==1);
        @(negedge clk);rst=1;repeat(5)@(negedge clk);rst=0;
        configure(2,9,1,18,4096);checking=1;launch();finish_frame();
        checking=0;
        // Cold reset during final physical drain; completion must not leak.
        configure(2,9,1,18,4096);launch();wait(dut.state==8 && stream_busy);
        @(negedge clk);rst=1;repeat(5)@(negedge clk);rst=0;
        configure(2,9,1,18,4096);checking=1;launch();finish_frame();
        checking=0;
        // A transport error is permanent and cannot authorize another frame.
        configure(2,9,2,18,4096);inject_error=1;launch();wait(fatal);
        repeat(20) @(negedge clk); if(!busy || req || !error) $fatal(1,"fault not quarantined");
        rst=1;repeat(5) @(negedge clk);rst=0;inject_error=0;
        configure(2,7,1,14,4096);checking=1;launch();finish_frame();
        $display("LCD_DMA_PASS all formats, native frames, unaligned/pitched/row boundaries, stalls, abort, fault, cold reset (%0d requests)",requests);
        $finish;
    end
    initial begin #2000000000; $fatal(1,"test watchdog"); end
endmodule
