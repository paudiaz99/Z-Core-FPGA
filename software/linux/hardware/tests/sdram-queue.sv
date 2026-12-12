`timescale 1ns/1ps
// CPU SDRAM path below the interconnect against the actual controller:
// axi_bst_adapter -> bst_arb2 -> bst_cdc -> sdram_axi_top_stream16 (burst
// engine, Sdram_Control, refresh) -> SDRAM chip model, plus the adapter's
// single-transfer port into the same controller and an LCD-like host on the
// arbiter's second port. Back-to-back line writes and reads (queued bursts
// with no idle gap at the engine), same line and row-crossing patterns,
// write-then-read of one line, single transfers, all across refresh. Every
// word is checked against a reference updated in issue order.
module sdram_queue_tb;
    reg clk=0; always #10 clk=~clk;
    reg rst_n=0;
    integer checks=0, errors=0;
    task check(input cond, input [1023:0] msg);
        begin checks=checks+1; if(!cond) begin errors=errors+1; $display("  [FAIL] %0s (t=%0t)",msg,$time); end end
    endtask

    reg [31:0] ref_w [0:16383];          // words 0x00000..0x0ffff (64 KiB)

    reg  [25:0] s_awaddr=0, s_araddr=0;
    reg  [7:0]  s_awlen=0, s_arlen=0;
    reg         s_awvalid=0, s_wvalid=0, s_wlast=0, s_bready=0, s_arvalid=0, s_rready=0;
    reg  [31:0] s_wdata=0;
    wire        s_awready, s_wready, s_bvalid, s_arready, s_rvalid, s_rlast;
    wire [1:0]  s_bresp, s_rresp;
    wire [31:0] s_rdata;

    wire [25:0] l_awaddr, l_araddr; wire [31:0] l_wdata, l_rdata; wire [3:0] l_wstrb;
    wire l_awvalid,l_awready,l_wvalid,l_wready,l_bvalid,l_bready,l_arvalid,l_arready,l_rvalid,l_rready;
    wire [1:0] l_bresp,l_rresp;

    wire         cpu_req, cpu_we, cpu_ack, cpu_done, cpu_error, cpu_busy, cpu_fault;
    wire [1:0]   cpu_lenm1; wire [25:0] cpu_addr; wire [127:0] cpu_wdata, cpu_rdata;
    reg          lcd_req=0; reg [25:0] lcd_addr=0;
    wire         lcd_ack, lcd_done, lcd_error, lcd_busy, lcd_fault; wire [127:0] lcd_rdata;
    wire         h_req,h_we,h_ack,h_done,h_error,h_busy,h_fault,h_link;
    wire [1:0]   h_lenm1; wire [25:0] h_addr; wire [127:0] h_wdata,h_rdata;
    wire         c_req,c_we,c_ack,c_done,c_error; wire [1:0] c_lenm1; wire [25:0] c_addr; wire [127:0] c_wdata,c_rdata;
    wire dram_clk, backend_n, chip_clk;
    wire [12:0] da; wire [1:0] ba; wire casn,cke,csn,ldqm,rasn,udqm,wen; wire [15:0] dq;
    wire [4:0] debug_state;

    axi_bst_adapter #(.ADDR_WIDTH(26)) adapter (
        .clk(clk), .rst_n(rst_n),
        .s_awaddr(s_awaddr), .s_awlen(s_awlen), .s_awvalid(s_awvalid), .s_awready(s_awready),
        .s_wdata(s_wdata), .s_wstrb(4'hF), .s_wlast(s_wlast), .s_wvalid(s_wvalid), .s_wready(s_wready),
        .s_bresp(s_bresp), .s_bvalid(s_bvalid), .s_bready(s_bready),
        .s_araddr(s_araddr), .s_arlen(s_arlen), .s_arvalid(s_arvalid), .s_arready(s_arready),
        .s_rdata(s_rdata), .s_rresp(s_rresp), .s_rlast(s_rlast), .s_rvalid(s_rvalid), .s_rready(s_rready),
        .m_awaddr(l_awaddr), .m_awvalid(l_awvalid), .m_awready(l_awready),
        .m_wdata(l_wdata), .m_wstrb(l_wstrb), .m_wvalid(l_wvalid), .m_wready(l_wready),
        .m_bresp(l_bresp), .m_bvalid(l_bvalid), .m_bready(l_bready),
        .m_araddr(l_araddr), .m_arvalid(l_arvalid), .m_arready(l_arready),
        .m_rdata(l_rdata), .m_rresp(l_rresp), .m_rvalid(l_rvalid), .m_rready(l_rready),
        .h_req(cpu_req), .h_we(cpu_we), .h_lenm1(cpu_lenm1), .h_addr(cpu_addr), .h_wdata(cpu_wdata),
        .h_ack(cpu_ack), .h_done(cpu_done), .h_rdata(cpu_rdata), .h_error(cpu_error), .h_busy(cpu_busy)
`ifndef OLD_SDRAM_PATH
        , .h_link(h_link)
`endif
    );
    bst_arb2 arb (
        .clk(clk), .rst_n(rst_n),
        .a_req(cpu_req), .a_we(cpu_we), .a_lenm1(cpu_lenm1), .a_addr(cpu_addr), .a_wdata(cpu_wdata),
        .a_ack(cpu_ack), .a_done(cpu_done), .a_rdata(cpu_rdata), .a_error(cpu_error), .a_busy(cpu_busy), .a_fault(cpu_fault),
        .b_req(lcd_req), .b_we(1'b0), .b_lenm1(2'd3), .b_addr(lcd_addr), .b_wdata(128'b0),
        .b_ack(lcd_ack), .b_done(lcd_done), .b_rdata(lcd_rdata), .b_error(lcd_error), .b_busy(lcd_busy), .b_fault(lcd_fault),
        .h_req(h_req), .h_we(h_we), .h_lenm1(h_lenm1), .h_addr(h_addr), .h_wdata(h_wdata),
        .h_ack(h_ack), .h_done(h_done), .h_rdata(h_rdata), .h_error(h_error), .h_busy(h_busy), .h_fault(h_fault)
`ifndef OLD_SDRAM_PATH
        , .h_link(h_link)
`endif
    );
    bst_cdc cdc (
        .clk_s(clk), .rst_s_n(rst_n), .clk_m(dram_clk), .rst_m_n(backend_n), .rst_epoch_n(backend_n),
        .h_req(h_req), .h_we(h_we), .h_lenm1(h_lenm1), .h_addr(h_addr), .h_wdata(h_wdata),
        .h_ack(h_ack), .h_done(h_done), .h_rdata(h_rdata), .h_error(h_error), .h_busy(h_busy), .h_fault(h_fault),
`ifndef OLD_SDRAM_PATH
        .h_link(h_link),
`endif
        .c_req(c_req), .c_we(c_we), .c_lenm1(c_lenm1), .c_addr(c_addr), .c_wdata(c_wdata),
        .c_ack(c_ack), .c_rdata(c_rdata), .c_done(c_done), .c_error(c_error)
    );
`ifdef OLD_SDRAM_PATH
    assign h_link = 1'b1;
`endif
    sdram_axi_top_stream16 dram(.clk_50mhz(clk),.rst_n(rst_n),
        .s_axi_awaddr(l_awaddr),.s_axi_awvalid(l_awvalid),.s_axi_awready(l_awready),
        .s_axi_wdata(l_wdata),.s_axi_wstrb(l_wstrb),.s_axi_wvalid(l_wvalid),.s_axi_wready(l_wready),
        .s_axi_bresp(l_bresp),.s_axi_bvalid(l_bvalid),.s_axi_bready(l_bready),
        .s_axi_araddr(l_araddr),.s_axi_arvalid(l_arvalid),.s_axi_arready(l_arready),
        .s_axi_rdata(l_rdata),.s_axi_rresp(l_rresp),.s_axi_rvalid(l_rvalid),.s_axi_rready(l_rready),
        .DRAM_ADDR(da),.DRAM_BA(ba),.DRAM_CAS_N(casn),.DRAM_CKE(cke),.DRAM_CLK(chip_clk),
        .DRAM_CS_N(csn),.DRAM_DQ(dq),.DRAM_LDQM(ldqm),.DRAM_RAS_N(rasn),.DRAM_UDQM(udqm),.DRAM_WE_N(wen),
        .bst_req(c_req),.bst_we(c_we),.bst_lenm1(c_lenm1),.bst_addr(c_addr),.bst_wdata(c_wdata),
        .bst_ack(c_ack),.bst_rdata(c_rdata),.bst_done(c_done),.bst_error(c_error),
        .debug_state(debug_state),.debug_busy(),.debug_wr_full(),.debug_rd_empty(),
        .debug_wr_count(),.debug_rd_count(),.debug_error(),.bst_state_dbg(),.bst_group_cnt(),
        .backend_rst_n(backend_n),.clk_sdram(dram_clk));
    sdram_chip chip(.clk(chip_clk),.cke(cke),.cs_n(csn),.ras_n(rasn),.cas_n(casn),.we_n(wen),
        .sa(da),.ba(ba),.dq(dq),.dqm({udqm,ldqm}));

    // engine bursts started back to back (no idle cycle between done and the
    // next start) prove the queue reached the controller
    integer zero_gap=0, e_starts=0; reg done_q=0;
    always @(posedge dram_clk) begin
        if (c_req && dram.u_burst.state==5'd0 && !c_error) begin end
        if (dram.u_burst.state==5'd0 && dram.u_burst.state_next!=5'd0) begin
            e_starts=e_starts+1; if (done_q) zero_gap=zero_gap+1;
        end
        done_q <= c_done;
    end
    integer bst_err_seen=0;
    always @(posedge dram_clk) if (c_error) bst_err_seen=1;

    // LCD-like host reads a region the CPU wrote once at the start
    reg lcd_en=0; reg [1:0] lcd_st=0; reg [3:0] lcd_gap=0;
    integer lcd_served=0, lcd_bad=0;
    always @(posedge clk) begin
        case (lcd_st)
            0: if (lcd_en && lcd_gap==0 && !lcd_busy) begin lcd_req<=1; lcd_addr<=26'h0c000 + (($urandom%256)<<4); lcd_st<=1; end
               else if (lcd_gap!=0) lcd_gap<=lcd_gap-1;
            1: if (lcd_ack) begin lcd_req<=0; lcd_st<=2; end
            2: if (lcd_done) begin
                lcd_served=lcd_served+1;
                if (lcd_rdata !== {ref_w[lcd_addr[15:2]+3],ref_w[lcd_addr[15:2]+2],ref_w[lcd_addr[15:2]+1],ref_w[lcd_addr[15:2]]}) lcd_bad=lcd_bad+1;
                lcd_gap<=$urandom%10; lcd_st<=0;
            end
            default: lcd_st<=0;
        endcase
    end

    // ---------------- CPU AXI drivers ----------------
    integer rd_bad=0, rlast_bad=0, nbeats, guard;
    reg [25:0] la [0:63];
    task read_lines(input integer n, input integer rand_ready);
        integer ar_i, exp_line, exp_beat; reg hs_ar, hs_r;
        begin
            nbeats=0; ar_i=0; guard=0;
            @(negedge clk); s_araddr=la[0]; s_arlen=3; s_arvalid=1; s_rready=1;
            while (nbeats < 4*n) begin
                #1; hs_ar=s_arvalid&&s_arready; hs_r=s_rvalid&&s_rready;
                if (hs_r) begin
                    exp_line=nbeats/4; exp_beat=nbeats%4;
                    if (s_rdata!==ref_w[la[exp_line][15:2]+exp_beat]) begin
                        rd_bad=rd_bad+1;
                        if (rd_bad<5) $display("  read mismatch %h+%0d: got %h exp %h t=%0t",la[exp_line],exp_beat,s_rdata,ref_w[la[exp_line][15:2]+exp_beat],$time);
                    end
                    if (s_rlast!==(exp_beat==3)) rlast_bad=rlast_bad+1;
                    nbeats=nbeats+1;
                end
                @(negedge clk);
                if (hs_ar) begin ar_i=ar_i+1; if (ar_i<n) s_araddr=la[ar_i]; else s_arvalid=0; end
                s_rready = rand_ready ? ($urandom%4!=0) : 1;
                guard=guard+1; if (guard>200000) begin $display("TIMEOUT: read hung"); $finish; end
            end
            s_rready=0; s_arvalid=0;
        end
    endtask
    task write_lines(input integer n);
        integer aw_i, w_k, nb; reg hs_aw, hs_w, hs_b; reg [31:0] v;
        begin
            aw_i=0; w_k=0; nb=0; guard=0;
            @(negedge clk); s_awaddr=la[0]; s_awlen=3; s_awvalid=1;
            v=$urandom; s_wdata=v; ref_w[la[0][15:2]]=v; s_wvalid=1; s_wlast=0; s_bready=1;
            while (nb<n) begin
                #1; hs_aw=s_awvalid&&s_awready; hs_w=s_wvalid&&s_wready; hs_b=s_bvalid&&s_bready;
                if (hs_b && s_bresp!=0) rd_bad=rd_bad+1000;
                @(negedge clk);
                if (hs_aw) s_awvalid=0;
                if (hs_b) nb=nb+1;
                if (hs_w) begin
                    w_k=w_k+1;
                    if (w_k%4==0) begin
                        aw_i=aw_i+1;
                        if (aw_i<n) begin
                            s_awaddr=la[aw_i]; s_awvalid=1; v=$urandom; s_wdata=v; s_wlast=0;
                            ref_w[la[aw_i][15:2]]=v;
                        end else s_wvalid=0;
                    end else begin
                        v=$urandom; s_wdata=v; s_wlast=(w_k%4==3);
                        ref_w[la[aw_i][15:2]+(w_k%4)]=v;
                    end
                end
                guard=guard+1; if (guard>200000) begin $display("TIMEOUT: write hung"); $finish; end
            end
            s_bready=0; s_wvalid=0; s_awvalid=0;
        end
    endtask
    task single_rw(input [25:0] a);
        reg [31:0] v; reg done_b, done_r;
        begin
            v=$urandom; guard=0;
            @(negedge clk); s_awaddr=a; s_awlen=0; s_awvalid=1; s_wdata=v; s_wvalid=1; s_wlast=1; s_bready=1;
            done_b=0;
            while (!done_b) begin
                #1; if (s_awvalid&&s_awready) begin @(negedge clk); s_awvalid=0; end
                else if (s_wvalid&&s_wready) begin @(negedge clk); s_wvalid=0; end
                else if (s_bvalid&&s_bready) begin done_b=1; @(negedge clk); end
                else @(negedge clk);
                guard=guard+1; if (guard>200000) begin $display("TIMEOUT: single write"); $finish; end
            end
            s_awvalid=0; s_wvalid=0; s_bready=0; ref_w[a[15:2]]=v;
            @(negedge clk); s_araddr=a; s_arlen=0; s_arvalid=1; s_rready=1; done_r=0;
            while (!done_r) begin
                #1; if (s_arvalid&&s_arready) begin @(negedge clk); s_arvalid=0; end
                else if (s_rvalid&&s_rready) begin if (s_rdata!==v) rd_bad=rd_bad+1; done_r=1; @(negedge clk); end
                else @(negedge clk);
                guard=guard+1; if (guard>200000) begin $display("TIMEOUT: single read"); $finish; end
            end
            s_arvalid=0; s_rready=0;
        end
    endtask

    integer i, k, op, n, bad;
    initial begin
        repeat(5) @(negedge clk); rst_n=1;
        wait(debug_state==6); $display("SDRAM initialized at %0t",$time);
        repeat(20) @(negedge clk);
        // fill 0x0c000..0x0cfff (LCD region) and 0x00000..0x03fff
        for (k=0; k<4; k=k+1) begin for (i=0;i<64;i=i+1) la[i]=26'h0c000+((k*64+i)<<4); write_lines(64); end
        for (k=0; k<16; k=k+1) begin for (i=0;i<64;i=i+1) la[i]=((k*64+i)<<4); write_lines(64); end
        for (k=0; k<16; k=k+1) begin for (i=0;i<64;i=i+1) la[i]=((k*64+i)<<4); read_lines(64, k%2); end
        check(rd_bad==0 && rlast_bad==0, "fill and read back 1024 lines with back-to-back bursts");
        lcd_en=1;
        for (op=0; op<400; op=op+1) begin
            n=1+($urandom%8);
            case ($urandom%6)
                0: begin for (i=0;i<n;i=i+1) la[i]=(($urandom%1024)<<4); write_lines(n); end            // scattered rows
                1: begin la[0]=(($urandom%1024)<<4); for (i=1;i<n;i=i+1) la[i]=la[0]; write_lines(n); end  // same line repeatedly
                2: begin la[0]=(($urandom%960)<<4); for (i=1;i<n;i=i+1) la[i]=la[i-1]+16; write_lines(n);   // sequential, crosses rows
                         read_lines(n, 1); end
                3: begin la[0]=(($urandom%1024)<<4); write_lines(1); for (i=1;i<n;i=i+1) la[i]=la[0]; read_lines(n, 1); end // write then read same line
                4: begin for (i=0;i<n;i=i+1) la[i]=(($urandom%1024)<<4); read_lines(n, 1); end
                default: single_rw((($urandom%4096)<<2));
            endcase
        end
        lcd_en=0; repeat(400) @(negedge clk);
        for (k=0; k<16; k=k+1) begin for (i=0;i<64;i=i+1) la[i]=((k*64+i)<<4); read_lines(64, 1); end
        check(rd_bad==0 && rlast_bad==0, "random back-to-back line writes, reads and single transfers stay correct");
        check(lcd_bad==0 && lcd_served>100, "LCD host reads stay correct under CPU bursts");
        check(bst_err_seen==0, "the burst engine never reports a timeout error");
        check(zero_gap>100, "bursts reach the engine back to back");
        $display("engine starts=%0d back-to-back=%0d lcd=%0d", e_starts, zero_gap, lcd_served);
        if (errors==0) $display("SDRAM_QUEUE_PASS (%0d checks)", checks);
        else $display("SDRAM_QUEUE_FAIL %0d of %0d checks", errors, checks);
        $finish;
    end
    initial begin #900000000; $display("TIMEOUT: watchdog"); $finish; end
endmodule
