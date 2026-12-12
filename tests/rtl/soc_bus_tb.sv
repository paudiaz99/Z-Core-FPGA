`timescale 1ns/1ps
module soc_bus_tb;
    reg clk_s = 0, clk_m = 0, rstn = 0;
    always #10 clk_s = ~clk_s;
    always #4.85 clk_m = ~clk_m;
    reg [1:0] rm = 0;
    always @(posedge clk_m or negedge rstn) if (!rstn) rm <= 0; else rm <= {rm[0], 1'b1};
    wire rst_m_n = rm[1];

    integer checks = 0, errors = 0;
    task check(input cond, input [1023:0] msg);
        begin checks = checks + 1; if (!cond) begin errors = errors + 1; $display("  [FAIL] %0s (t=%0t)", msg, $time); end end
    endtask

    reg [31:0] sd [0:4095];
    reg [31:0] sd_ref [0:4095];
    reg [31:0] io_ref [0:255];

    reg          mem_req = 0, mem_wen = 0, mem_burst = 0, mem_post = 0;
    reg  [31:0]  mem_addr = 0, mem_wdata = 0;
    reg  [127:0] mem_wline = 0;
    reg  [3:0]   mem_wstrb = 4'hF;
    wire [31:0]  mem_rdata;
    wire         mem_rvalid, mem_ready, mem_busy, mem_wr_out;
    wire [1:0]   mem_rbeat;
    reg          q_req = 0;
    reg  [31:0]  q_addr = 0;
    reg  [1:0]   q_slot = 0;
    wire         q_gnt, q_rvalid, q_rlast;
    wire [2:0]   q_rid;
    wire [1:0]   q_rbeat;
    wire [1:0]   q_rslot = q_rid[1:0];

    wire [2:0]  s_awid, s_bid, s_arid, s_rid;
    wire [31:0] s_awaddr, s_wdata, s_araddr, s_rdata;
    wire [2:0]  s_awprot, s_arprot;
    wire [3:0]  s_wstrb;
    wire [1:0]  s_bresp, s_rresp;
    wire [7:0]  s_arlen, s_awlen;
    wire        s_awvalid, s_awready, s_wvalid, s_wready, s_wlast, s_bvalid, s_bready;
    wire        s_arvalid, s_arready, s_rvalid, s_rready, s_rlast;

    axil_master u_master (
        .clk(clk_s), .rstn(rstn),
        .mem_req(mem_req), .mem_wen(mem_wen), .mem_burst(mem_burst), .mem_post(mem_post), .mem_addr(mem_addr),
        .mem_wdata(mem_wdata), .mem_wline(mem_wline), .mem_wstrb(mem_wstrb),
        .mem_rdata(mem_rdata), .mem_rvalid(mem_rvalid), .mem_rbeat(mem_rbeat), .mem_ready(mem_ready),
        .mem_busy(mem_busy), .mem_wr_out(mem_wr_out),
        .q_req(q_req), .q_addr(q_addr), .q_id({1'b1, q_slot}), .q_gnt(q_gnt), .q_rvalid(q_rvalid),
        .q_rid(q_rid), .q_rbeat(q_rbeat), .q_rlast(q_rlast), .perf_q_out(),
        .m_axil_awid(s_awid), .m_axil_awaddr(s_awaddr), .m_axil_awprot(s_awprot), .m_axil_awlen(s_awlen),
        .m_axil_awvalid(s_awvalid), .m_axil_awready(s_awready),
        .m_axil_wdata(s_wdata), .m_axil_wstrb(s_wstrb), .m_axil_wlast(s_wlast), .m_axil_wvalid(s_wvalid), .m_axil_wready(s_wready),
        .m_axil_bid(s_bid), .m_axil_bresp(s_bresp), .m_axil_bvalid(s_bvalid), .m_axil_bready(s_bready),
        .m_axil_arid(s_arid), .m_axil_araddr(s_araddr), .m_axil_arprot(s_arprot), .m_axil_arlen(s_arlen),
        .m_axil_arvalid(s_arvalid), .m_axil_arready(s_arready),
        .m_axil_rid(s_rid), .m_axil_rdata(s_rdata), .m_axil_rresp(s_rresp), .m_axil_rlast(s_rlast),
        .m_axil_rvalid(s_rvalid), .m_axil_rready(s_rready)
    );

    wire [63:0] m_awaddr, m_wdata, m_araddr, m_rdata;
    wire [5:0]  m_awprot, m_arprot;
    wire [7:0]  m_wstrb;
    wire [3:0]  m_bresp, m_rresp;
    wire [15:0] m_arlen, m_awlen;
    wire [1:0]  m_awvalid, m_awready, m_wvalid, m_wready, m_wlast, m_bvalid, m_bready;
    wire [1:0]  m_arvalid, m_arready, m_rvalid, m_rready;
    axil_interconnect #(
        .S_COUNT(1), .M_COUNT(2), .M_REGIONS(1),
        .M_BASE_ADDR({32'h0001_0000, 32'h0000_0000}),
        .M_ADDR_WIDTH({32'd10, 32'd14})
    ) u_ic (
        .clk(clk_s), .rst(~rstn),
        .s_axil_awid(s_awid), .s_axil_bid(s_bid), .s_axil_arid(s_arid), .s_axil_rid(s_rid),
        .s_axil_arlen(s_arlen), .s_axil_rlast(s_rlast), .s_axil_awlen(s_awlen), .s_axil_wlast(s_wlast),
        .m_axil_arlen(m_arlen), .m_axil_awlen(m_awlen), .m_axil_wlast(m_wlast),
        .s_axil_awaddr(s_awaddr), .s_axil_awprot(s_awprot), .s_axil_awvalid(s_awvalid), .s_axil_awready(s_awready),
        .s_axil_wdata(s_wdata), .s_axil_wstrb(s_wstrb), .s_axil_wvalid(s_wvalid), .s_axil_wready(s_wready),
        .s_axil_bresp(s_bresp), .s_axil_bvalid(s_bvalid), .s_axil_bready(s_bready),
        .s_axil_araddr(s_araddr), .s_axil_arprot(s_arprot), .s_axil_arvalid(s_arvalid), .s_axil_arready(s_arready),
        .s_axil_rdata(s_rdata), .s_axil_rresp(s_rresp), .s_axil_rvalid(s_rvalid), .s_axil_rready(s_rready),
        .m_axil_awaddr(m_awaddr), .m_axil_awprot(m_awprot), .m_axil_awvalid(m_awvalid), .m_axil_awready(m_awready),
        .m_axil_wdata(m_wdata), .m_axil_wstrb(m_wstrb), .m_axil_wvalid(m_wvalid), .m_axil_wready(m_wready),
        .m_axil_bresp(m_bresp), .m_axil_bvalid(m_bvalid), .m_axil_bready(m_bready),
        .m_axil_araddr(m_araddr), .m_axil_arprot(m_arprot), .m_axil_arvalid(m_arvalid), .m_axil_arready(m_arready),
        .m_axil_rdata(m_rdata), .m_axil_rresp(m_rresp), .m_axil_rvalid(m_rvalid), .m_axil_rready(m_rready)
    );

    axil_ram #(.ADDR_WIDTH(10)) u_io (
        .clk(clk_s), .rstn(rstn),
        .s_axil_awid(3'b0), .s_axil_arid(3'b0), .s_axil_bid(), .s_axil_rid(),
        .s_axil_awaddr(m_awaddr[41:32]), .s_axil_awprot(m_awprot[5:3]), .s_axil_awlen(m_awlen[15:8]), .s_axil_awvalid(m_awvalid[1]), .s_axil_awready(m_awready[1]),
        .s_axil_wdata(m_wdata[63:32]), .s_axil_wstrb(m_wstrb[7:4]), .s_axil_wlast(m_wlast[1]), .s_axil_wvalid(m_wvalid[1]), .s_axil_wready(m_wready[1]),
        .s_axil_bresp(m_bresp[3:2]), .s_axil_bvalid(m_bvalid[1]), .s_axil_bready(m_bready[1]),
        .s_axil_araddr(m_araddr[41:32]), .s_axil_arprot(m_arprot[5:3]), .s_axil_arlen(m_arlen[15:8]), .s_axil_arvalid(m_arvalid[1]), .s_axil_arready(m_arready[1]),
        .s_axil_rdata(m_rdata[63:32]), .s_axil_rresp(m_rresp[3:2]), .s_axil_rlast(), .s_axil_rvalid(m_rvalid[1]), .s_axil_rready(m_rready[1])
    );

    wire [25:0]  l_awaddr, l_araddr;
    wire         l_awvalid, l_wvalid, l_bready, l_arvalid, l_rready;
    wire [31:0]  l_wdata;
    wire [3:0]   l_wstrb;
    reg          l_awready = 0, l_wready = 0, l_bvalid = 0, l_arready = 0, l_rvalid = 0;
    reg  [31:0]  l_rdata = 0;
    integer      bi;
    always @(posedge clk_s) begin
        l_arready <= 0; l_awready <= 0; l_wready <= 0;
        if (l_arvalid && !l_arready && !l_rvalid) begin
            l_arready <= 1; l_rvalid <= 1; l_rdata <= sd[l_araddr[13:2]];
        end else if (l_rvalid && l_rready) l_rvalid <= 0;
        if (l_awvalid && l_wvalid && !l_awready && !l_bvalid) begin
            l_awready <= 1; l_wready <= 1; l_bvalid <= 1;
            for (bi = 0; bi < 4; bi = bi + 1) if (l_wstrb[bi]) sd[l_awaddr[13:2]][8*bi +: 8] <= l_wdata[8*bi +: 8];
        end else if (l_bvalid && l_bready) l_bvalid <= 0;
    end

    wire         cpu_req, cpu_we, cpu_ack, cpu_done, cpu_error, cpu_busy, cpu_fault;
    wire [1:0]   cpu_lenm1;
    wire [25:0]  cpu_addr;
    wire [127:0] cpu_wdata, cpu_rdata;
    reg          lcd_req = 0;
    reg  [25:0]  lcd_addr = 0;
    wire         lcd_ack, lcd_done, lcd_error, lcd_busy, lcd_fault;
    wire [127:0] lcd_rdata;
    wire         h_req, h_we, h_ack, h_done, h_error, h_busy, h_fault, h_link;
    wire [1:0]   h_lenm1;
    wire [25:0]  h_addr;
    wire [127:0] h_wdata, h_rdata;
    wire         c_req, c_we;
    wire [1:0]   c_lenm1;
    wire [25:0]  c_addr;
    wire [127:0] c_wdata;
    reg          c_ack = 0, c_done = 0;
    reg  [127:0] c_rdata = 0;

    axi_bst_adapter #(.ADDR_WIDTH(26)) adapter (
        .clk(clk_s), .rst_n(rstn),
        .s_awaddr(m_awaddr[25:0]), .s_awlen(m_awlen[7:0]), .s_awvalid(m_awvalid[0]), .s_awready(m_awready[0]),
        .s_wdata(m_wdata[31:0]), .s_wstrb(m_wstrb[3:0]), .s_wlast(m_wlast[0]), .s_wvalid(m_wvalid[0]), .s_wready(m_wready[0]),
        .s_bresp(m_bresp[1:0]), .s_bvalid(m_bvalid[0]), .s_bready(m_bready[0]),
        .s_araddr(m_araddr[25:0]), .s_arlen(m_arlen[7:0]), .s_arvalid(m_arvalid[0]), .s_arready(m_arready[0]),
        .s_rdata(m_rdata[31:0]), .s_rresp(m_rresp[1:0]), .s_rlast(), .s_rvalid(m_rvalid[0]), .s_rready(m_rready[0]),
        .m_awaddr(l_awaddr), .m_awvalid(l_awvalid), .m_awready(l_awready),
        .m_wdata(l_wdata), .m_wstrb(l_wstrb), .m_wvalid(l_wvalid), .m_wready(l_wready),
        .m_bresp(2'b00), .m_bvalid(l_bvalid), .m_bready(l_bready),
        .m_araddr(l_araddr), .m_arvalid(l_arvalid), .m_arready(l_arready),
        .m_rdata(l_rdata), .m_rresp(2'b00), .m_rvalid(l_rvalid), .m_rready(l_rready),
        .h_req(cpu_req), .h_we(cpu_we), .h_lenm1(cpu_lenm1), .h_addr(cpu_addr), .h_wdata(cpu_wdata),
        .h_ack(cpu_ack), .h_done(cpu_done), .h_rdata(cpu_rdata), .h_error(cpu_error), .h_busy(cpu_busy)
`ifndef OLD_SDRAM_PATH
        , .h_link(h_link)
`endif
    );
    bst_arb2 arb (
        .clk(clk_s), .rst_n(rstn),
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
        .clk_s(clk_s), .rst_s_n(rstn), .clk_m(clk_m), .rst_m_n(rst_m_n), .rst_epoch_n(rst_m_n),
        .h_req(h_req), .h_we(h_we), .h_lenm1(h_lenm1), .h_addr(h_addr), .h_wdata(h_wdata),
        .h_ack(h_ack), .h_done(h_done), .h_rdata(h_rdata), .h_error(h_error), .h_busy(h_busy), .h_fault(h_fault),
`ifndef OLD_SDRAM_PATH
        .h_link(h_link),
`endif
        .c_req(c_req), .c_we(c_we), .c_lenm1(c_lenm1), .c_addr(c_addr), .c_wdata(c_wdata),
        .c_ack(c_ack), .c_rdata(c_rdata), .c_done(c_done), .c_error(1'b0)
    );
`ifdef OLD_SDRAM_PATH
    assign h_link = 1'b1;
`endif

    reg         e_busy = 0;
    reg  [6:0]  e_left = 0;
    reg  [25:0] e_addr;
    reg         e_we;
    reg  [127:0] e_wd;
    always @(posedge clk_m) begin
        c_ack <= 0; c_done <= 0;
        if (!e_busy) begin
            if (c_req && rst_m_n) begin
                e_busy <= 1; e_addr <= c_addr; e_we <= c_we; e_wd <= c_wdata;
                e_left <= 20 + ($urandom % 25); c_ack <= 1;
            end
        end else if (e_left != 0) e_left <= e_left - 1;
        else begin
            e_busy <= 0; c_done <= 1;
            if (e_we) begin
                sd[e_addr[13:2]] <= e_wd[31:0];   sd[e_addr[13:2]+1] <= e_wd[63:32];
                sd[e_addr[13:2]+2] <= e_wd[95:64]; sd[e_addr[13:2]+3] <= e_wd[127:96];
            end else
                c_rdata <= {sd[e_addr[13:2]+3], sd[e_addr[13:2]+2], sd[e_addr[13:2]+1], sd[e_addr[13:2]]};
        end
    end

    reg lcd_en = 0; reg [1:0] lcd_st = 0; reg [3:0] lcd_gap = 0;
    integer lcd_served = 0, lcd_bad = 0;
    always @(posedge clk_s) begin
        case (lcd_st)
            0: if (lcd_en && lcd_gap == 0 && !lcd_busy) begin lcd_req <= 1; lcd_addr <= 26'h3000 + (($urandom % 64) << 4); lcd_st <= 1; end
               else if (lcd_gap != 0) lcd_gap <= lcd_gap - 1;
            1: if (lcd_ack) begin lcd_req <= 0; lcd_st <= 2; end
            2: if (lcd_done) begin
                lcd_served = lcd_served + 1;
                if (lcd_rdata !== {sd[lcd_addr[13:2]+3], sd[lcd_addr[13:2]+2], sd[lcd_addr[13:2]+1], sd[lcd_addr[13:2]]}) lcd_bad = lcd_bad + 1;
                lcd_gap <= $urandom % 12; lcd_st <= 0;
            end
            default: lcd_st <= 0;
        endcase
    end

    reg [127:0] q_exp [0:3];
    reg [3:0]   q_busy = 0;
    integer     q_bad = 0, q_done_n = 0;
    always @(posedge clk_s) begin
        if (q_rvalid) begin
            if (mem_rdata !== q_exp[q_rslot][32*q_rbeat +: 32]) q_bad = q_bad + 1;
            if (q_rlast) begin q_busy[q_rslot] = 1'b0; q_done_n = q_done_n + 1; end
        end
    end

    integer guard, k, op, line_i, nops, rd_bad = 0, rd_n = 0, wr_n = 0, max_wr_out = 0, io_n = 0;
    reg [127:0] wl, got;
    reg [31:0]  a, wv;
    always @(posedge clk_s) if (u_master.wr_out > max_wr_out) max_wr_out = u_master.wr_out;

    task issue(input wen, input burst, input post, input [31:0] addr, input [31:0] wd, input [127:0] wline, input [3:0] strb);
        begin
            @(negedge clk_s);
            mem_wen = wen; mem_burst = burst; mem_post = post; mem_addr = addr; mem_wdata = wd; mem_wline = wline; mem_wstrb = strb; mem_req = 1;
            guard = 0; got = 0;
            @(negedge clk_s);
            while (!mem_ready) begin
                if (mem_rvalid) got[32*mem_rbeat +: 32] = mem_rdata;
                @(negedge clk_s); guard = guard + 1;
                if (guard > 20000) begin $display("TIMEOUT: bus hung (wen=%0d burst=%0d addr=%h)", wen, burst, addr); $finish; end
            end
            if (mem_rvalid) got[32*mem_rbeat +: 32] = mem_rdata;
            mem_req = 0; mem_wen = 0; mem_burst = 0; mem_post = 0;
        end
    endtask
    function [127:0] ref_line(input [31:0] addr);
        ref_line = {sd_ref[addr[13:2]+3], sd_ref[addr[13:2]+2], sd_ref[addr[13:2]+1], sd_ref[addr[13:2]]};
    endfunction

    integer i;
    initial begin
        for (i = 0; i < 4096; i = i + 1) begin sd[i] = 32'h6000_0000 + i; sd_ref[i] = 32'h6000_0000 + i; end
        for (i = 0; i < 256; i = i + 1) begin u_io.mem[i] = 32'h1000_0000 + i; io_ref[i] = 32'h1000_0000 + i; end
        repeat (6) @(negedge clk_s); rstn = 1; repeat (12) @(negedge clk_s);
        lcd_en = 1;
        nops = 3000;
        for (op = 0; op < nops; op = op + 1) begin
            line_i = $urandom % 128;
            a = ((($urandom % 2) ? 32'h800 : 32'h0) | (line_i << 4)) & 32'h0000_0ff0;
            case ($urandom % 10)
                0, 1, 2, 3: begin
                    for (k = 0; k < 1 + ($urandom % 6); k = k + 1) begin
                        a = (($urandom % 256) << 4) & 32'h0000_0ff0;
                        wl = {$urandom, $urandom, $urandom, $urandom};
                        issue(1, 1, 1, a, 0, wl, 4'hF);
                        {sd_ref[a[13:2]+3], sd_ref[a[13:2]+2], sd_ref[a[13:2]+1], sd_ref[a[13:2]]} = wl;
                        wr_n = wr_n + 1;
                    end
                end
                4, 5: begin
                    wl = ref_line(a);
                    issue(0, 1, 0, a, 0, 0, 4'hF);
                    rd_n = rd_n + 1; if (got !== wl) rd_bad = rd_bad + 1;
                end
                6: begin
                    for (k = 0; k < 4; k = k + 1) if (!q_busy[k] && ($urandom % 2)) begin
                        a = (($urandom % 256) << 4) & 32'h0000_0ff0;
                        q_exp[k] = ref_line(a); q_busy[k] = 1'b1;
                        @(negedge clk_s); q_addr = a; q_slot = k; q_req = 1;
                        guard = 0;
                        while (!q_gnt) begin #1; if (q_gnt) begin end else begin @(negedge clk_s); guard = guard + 1;
                            if (guard > 20000) begin $display("TIMEOUT: q_gnt"); $finish; end end end
                        @(negedge clk_s); q_req = 0;
                    end
                end
                7: begin
                    wv = $urandom; a = (($urandom % 1024) << 2) & 32'h0000_0ffc;
                    issue(1, 0, 0, a, wv, 0, 4'hF); sd_ref[a[13:2]] = wv;
                    issue(0, 0, 0, a, 0, 0, 4'hF);
                    rd_n = rd_n + 1; if (got[31:0] !== wv) rd_bad = rd_bad + 1;
                end
                default: begin
                    wv = $urandom; a = 32'h0001_0000 | ((($urandom % 256)) << 2);
                    issue(1, 0, 0, a, wv, 0, 4'hF); io_ref[a[9:2]] = wv;
                    issue(0, 0, 0, a, 0, 0, 4'hF);
                    io_n = io_n + 1; if (got[31:0] !== wv) rd_bad = rd_bad + 1;
                end
            endcase
        end
        guard = 0;
        while ((q_busy != 0 || mem_wr_out) && guard < 20000) begin @(negedge clk_s); guard = guard + 1; end
        lcd_en = 0; repeat (400) @(negedge clk_s);
        check(guard < 20000, "all queued reads and posted writes complete");
        check(rd_bad == 0, "every blocking, single and MMIO read returns the reference data");
        check(q_bad == 0, "every queued line read returns the reference data");
        bi = 0;
        for (i = 0; i < 4096; i = i + 1) if (sd[i] !== sd_ref[i]) bi = bi + 1;
        check(bi == 0, "SDRAM contents match the reference after the run");
        check(lcd_bad == 0 && lcd_served > 20, "LCD host reads stay correct");
        check(max_wr_out >= 2, "posted writes overlapped on the bus");
        $display("ops=%0d line writes=%0d reads=%0d queued=%0d mmio=%0d lcd=%0d max posted outstanding=%0d",
                 nops, wr_n, rd_n, q_done_n, io_n, lcd_served, max_wr_out);
        if (errors == 0) $display("SOC_BUS_OK (%0d checks)", checks);
        else $display("[FAIL] %0d of %0d checks", errors, checks);
        $finish;
    end
endmodule
