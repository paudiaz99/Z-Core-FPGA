
`timescale 1ns/1ns

module axi_burst_tb;
    wire [2:0] s_awid, s_bid, s_arid, s_rid;
    localparam DATA_WIDTH = 32, ADDR_WIDTH = 32, STRB_WIDTH = 4;
    localparam M_COUNT = 2;
    localparam SINGLE_RD_CYCLES = 4;
    localparam SINGLE_WR_CYCLES = 4;

    reg clk = 0, rstn = 0;
    always #5 clk = ~clk;

    integer checks = 0, errors = 0;
    task check(input cond, input [1023:0] msg);
        begin
            checks = checks + 1;
            if (!cond) begin errors = errors + 1; $display("  [FAIL] %0s", msg); end
        end
    endtask

    reg         mem_req = 0, mem_wen = 0;
    reg  [31:0] mem_addr = 0, mem_wdata = 0;
    reg  [3:0]  mem_wstrb = 4'hF;
    wire [31:0] mem_rdata;
    wire        mem_ready, mem_busy;
`ifndef OLD_BUS
    reg          mem_burst = 0;
    reg          mem_post = 0;
    wire         mem_wr_out;
    reg  [127:0] mem_wline = 0;
    wire         mem_rvalid;
    wire [1:0]   mem_rbeat;
    wire [2:0]   pf_q_cnt, pf_wr_out;
    wire         pf_rd_busy, pf_rd_start, pf_wr_start, pf_wait;
`endif

    wire [31:0] s_awaddr, s_wdata, s_araddr, s_rdata;
    wire [2:0]  s_awprot, s_arprot;
    wire [3:0]  s_wstrb;
    wire [1:0]  s_bresp, s_rresp;
    wire        s_awvalid, s_awready, s_wvalid, s_wready, s_bvalid, s_bready;
    wire        s_arvalid, s_arready, s_rvalid, s_rready;
`ifndef OLD_BUS
    wire [7:0]  s_arlen, s_awlen;
    wire        s_rlast, s_wlast;
`endif

    axil_master u_master (
        .clk(clk), .rstn(rstn),
        .mem_req(mem_req), .mem_wen(mem_wen), .mem_addr(mem_addr),
        .mem_wdata(mem_wdata), .mem_wstrb(mem_wstrb),
        .mem_rdata(mem_rdata), .mem_ready(mem_ready), .mem_busy(mem_busy),
`ifndef OLD_BUS
        .mem_burst(mem_burst), .mem_wline(mem_wline),
        .mem_post(mem_post), .mem_wr_out(mem_wr_out),
        .mem_rvalid(mem_rvalid), .mem_rbeat(mem_rbeat),
        .perf_q_cnt(pf_q_cnt), .perf_wr_out(pf_wr_out), .perf_rd_busy(pf_rd_busy),
        .perf_rd_start(pf_rd_start), .perf_wr_start(pf_wr_start), .perf_wait(pf_wait),
        .m_axil_arlen(s_arlen), .m_axil_rlast(s_rlast),
        .m_axil_awlen(s_awlen), .m_axil_wlast(s_wlast),
`endif
        .m_axil_awid(s_awid), .m_axil_bid(s_bid), .m_axil_arid(s_arid), .m_axil_rid(s_rid),
        .q_req(1'b0), .q_addr(32'b0), .q_id(3'b001), .q_gnt(), .q_rvalid(), .q_rid(), .q_rbeat(), .q_rlast(),
        .perf_q_out(),
        .m_axil_awaddr(s_awaddr), .m_axil_awprot(s_awprot), .m_axil_awvalid(s_awvalid), .m_axil_awready(s_awready),
        .m_axil_wdata(s_wdata), .m_axil_wstrb(s_wstrb), .m_axil_wvalid(s_wvalid), .m_axil_wready(s_wready),
        .m_axil_bresp(s_bresp), .m_axil_bvalid(s_bvalid), .m_axil_bready(s_bready),
        .m_axil_araddr(s_araddr), .m_axil_arprot(s_arprot), .m_axil_arvalid(s_arvalid), .m_axil_arready(s_arready),
        .m_axil_rdata(s_rdata), .m_axil_rresp(s_rresp), .m_axil_rvalid(s_rvalid), .m_axil_rready(s_rready)
    );

    wire [M_COUNT*32-1:0] m_awaddr, m_wdata, m_araddr, m_rdata;
    wire [M_COUNT*3-1:0]  m_awprot, m_arprot;
    wire [M_COUNT*4-1:0]  m_wstrb;
    wire [M_COUNT*2-1:0]  m_bresp, m_rresp;
    wire [M_COUNT-1:0]    m_awvalid, m_awready, m_wvalid, m_wready, m_bvalid, m_bready;
    wire [M_COUNT-1:0]    m_arvalid, m_arready, m_rvalid, m_rready;
`ifndef OLD_BUS
    wire [M_COUNT*8-1:0]  m_arlen, m_awlen;
    wire [M_COUNT-1:0]    m_wlast;
`endif

    axil_interconnect #(
        .S_COUNT(1), .M_COUNT(M_COUNT), .M_REGIONS(1),
        .M_BASE_ADDR({32'h0001_0000, 32'h0000_0000}),
        .M_ADDR_WIDTH({32'd16, 32'd16})
    ) u_ic (
        .clk(clk), .rst(~rstn),
`ifndef OLD_BUS
        .s_axil_arlen(s_arlen), .s_axil_rlast(s_rlast),
        .s_axil_awlen(s_awlen), .s_axil_wlast(s_wlast),
        .m_axil_arlen(m_arlen), .m_axil_awlen(m_awlen), .m_axil_wlast(m_wlast),
`endif
        .s_axil_awid(s_awid), .s_axil_bid(s_bid), .s_axil_arid(s_arid), .s_axil_rid(s_rid),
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

    reg stall_en = 0;
    reg gate_r = 1, gate_w = 1, gate_b = 1;
    wire ram_rvalid, ram_wready, ram_bvalid;
    wire r_hs = ram_rvalid && gate_r && m_rready[0];
    wire w_hs = m_wvalid[0] && gate_w && ram_wready;
    wire b_hs = ram_bvalid && gate_b && m_bready[0];
    always @(posedge clk) begin
        if (!stall_en) begin gate_r <= 1; gate_w <= 1; gate_b <= 1; end
        else begin
            if (!gate_r || r_hs || !ram_rvalid) gate_r <= ($urandom % 4) == 0;
            if (!u_ram0.wr_burst_active) gate_w <= 1;
            else if (!gate_w || w_hs || !m_wvalid[0]) gate_w <= ($urandom % 4) == 0;
            if (!gate_b || b_hs || !ram_bvalid) gate_b <= ($urandom % 4) == 0;
        end
    end
    integer stall_r = 0, stall_w = 0, stall_b = 0;
    always @(posedge clk) begin
        if (ram_rvalid && !gate_r) stall_r = stall_r + 1;
        if (m_wvalid[0] && ram_wready && !gate_w) stall_w = stall_w + 1;
        if (ram_bvalid && !gate_b) stall_b = stall_b + 1;
    end
    assign m_rvalid[0] = ram_rvalid && gate_r;
    assign m_wready[0] = ram_wready && gate_w;
    assign m_bvalid[0] = ram_bvalid && gate_b;

    axil_ram #(.ADDR_WIDTH(16)) u_ram0 (
        .clk(clk), .rstn(rstn),
`ifndef OLD_BUS
        .s_axil_arlen(m_arlen[7:0]), .s_axil_rlast(),
        .s_axil_awlen(m_awlen[7:0]), .s_axil_wlast(m_wlast[0]),
`endif
        .s_axil_awaddr(m_awaddr[15:0]), .s_axil_awprot(m_awprot[2:0]), .s_axil_awvalid(m_awvalid[0]), .s_axil_awready(m_awready[0]),
        .s_axil_wdata(m_wdata[31:0]), .s_axil_wstrb(m_wstrb[3:0]), .s_axil_wvalid(m_wvalid[0] && gate_w), .s_axil_wready(ram_wready),
        .s_axil_bresp(m_bresp[1:0]), .s_axil_bvalid(ram_bvalid), .s_axil_bready(m_bready[0] && gate_b),
        .s_axil_araddr(m_araddr[15:0]), .s_axil_arprot(m_arprot[2:0]), .s_axil_arvalid(m_arvalid[0]), .s_axil_arready(m_arready[0]),
        .s_axil_rdata(m_rdata[31:0]), .s_axil_rresp(m_rresp[1:0]), .s_axil_rvalid(ram_rvalid), .s_axil_rready(m_rready[0] && gate_r)
    );

    axil_ram #(.ADDR_WIDTH(16)) u_ram1 (
        .clk(clk), .rstn(rstn),
`ifndef OLD_BUS
        .s_axil_arlen(m_arlen[15:8]), .s_axil_rlast(),
        .s_axil_awlen(m_awlen[15:8]), .s_axil_wlast(m_wlast[1]),
`endif
        .s_axil_awaddr(m_awaddr[47:32]), .s_axil_awprot(m_awprot[5:3]), .s_axil_awvalid(m_awvalid[1]), .s_axil_awready(m_awready[1]),
        .s_axil_wdata(m_wdata[63:32]), .s_axil_wstrb(m_wstrb[7:4]), .s_axil_wvalid(m_wvalid[1]), .s_axil_wready(m_wready[1]),
        .s_axil_bresp(m_bresp[3:2]), .s_axil_bvalid(m_bvalid[1]), .s_axil_bready(m_bready[1]),
        .s_axil_araddr(m_araddr[47:32]), .s_axil_arprot(m_arprot[5:3]), .s_axil_arvalid(m_arvalid[1]), .s_axil_arready(m_arready[1]),
        .s_axil_rdata(m_rdata[63:32]), .s_axil_rresp(m_rresp[3:2]), .s_axil_rvalid(m_rvalid[1]), .s_axil_rready(m_rready[1])
    );

    integer ar_hs = 0, aw_hs = 0, b_cnt = 0, w_beats = 0, r_beats = 0;
    integer rlast_early = 0, wlast_early = 0, rlast_seen = 0, wlast_seen = 0;
    reg [7:0] last_arlen = 0, last_awlen = 0;
    always @(posedge clk) begin
        if (s_arvalid && s_arready) begin ar_hs = ar_hs + 1; `ifndef OLD_BUS last_arlen = s_arlen; `endif end
        if (s_awvalid && s_awready) begin aw_hs = aw_hs + 1; `ifndef OLD_BUS last_awlen = s_awlen; `endif end
        if (s_bvalid && s_bready) b_cnt = b_cnt + 1;
`ifndef OLD_BUS
        if (s_rvalid && s_rready) begin
            if (s_rlast) begin rlast_seen = rlast_seen + 1; if (r_beats != last_arlen) rlast_early = rlast_early + 1; r_beats = 0; end
            else r_beats = r_beats + 1;
        end
        if (s_wvalid && s_wready) begin
            if (s_wlast) begin wlast_seen = wlast_seen + 1; if (w_beats != last_awlen) wlast_early = wlast_early + 1; w_beats = 0; end
            else w_beats = w_beats + 1;
        end
`endif
    end
    integer wr_outstanding = 0, max_wr_outstanding = 0;
    integer t_b0 = 0, t_aw1 = 0;
    always @(posedge clk) begin
        wr_outstanding = aw_hs - b_cnt;
        if (wr_outstanding > max_wr_outstanding) max_wr_outstanding = wr_outstanding;
        if (m_bvalid[0] && m_bready[0]) t_b0 = $time;
        if (m_awvalid[1] && m_awready[1]) t_aw1 = $time;
    end
`ifndef OLD_BUS
    integer pf_wo = 0, pf_rbeats = 0, pf_bad = 0, pf_max_wr = 0;
    integer pf_rd_starts = 0, pf_wr_starts = 0, pf_ar_new = 0, pf_aw_new = 0, pf_waits = 0;
    reg pf_aw_v = 0, pf_aw_f = 0, pf_ar_v = 0, pf_ar_f = 0;
    reg [1:0] pf_rd = 0;
    always @(posedge clk) begin : pf_monitor
        integer wcur;
        reg aw_new, ar_new, last;
        if (rstn) begin
            aw_new = s_awvalid && (!pf_aw_v || pf_aw_f);
            ar_new = s_arvalid && (!pf_ar_v || pf_ar_f);
            wcur = pf_wo + (aw_new ? 1 : 0);
            if (ar_new) pf_rd = 1;
            if (pf_wr_out !== wcur || pf_rd_busy !== (pf_rd != 0) || pf_q_cnt !== 3'd0) begin
                if (pf_bad < 5) $display("  perf tap mismatch t=%0t: wr_out %0d/%0d rd_busy %0d/%0d",
                                         $time, pf_wr_out, wcur, pf_rd_busy, pf_rd != 0);
                pf_bad = pf_bad + 1;
            end
            if (wcur > pf_max_wr) pf_max_wr = wcur;
            pf_rd_starts = pf_rd_starts + pf_rd_start; pf_wr_starts = pf_wr_starts + pf_wr_start;
            pf_ar_new = pf_ar_new + ar_new; pf_aw_new = pf_aw_new + aw_new; pf_waits = pf_waits + pf_wait;
            if (s_arvalid && s_arready) pf_rbeats = s_arlen + 1;
            last = 0;
            if (s_rvalid && s_rready && pf_rbeats > 0) begin
                pf_rbeats = pf_rbeats - 1;
                last = (pf_rbeats == 0);
            end
            if (pf_rd == 2) pf_rd = 0;
            else if (pf_rd == 1 && last) pf_rd = 2;
            pf_wo = wcur - ((s_bvalid && s_bready) ? 1 : 0);
            pf_aw_v = s_awvalid; pf_aw_f = s_awvalid && s_awready;
            pf_ar_v = s_arvalid; pf_ar_f = s_arvalid && s_arready;
        end
    end
`endif
    task clear_counts;
        begin ar_hs = 0; aw_hs = 0; b_cnt = 0; rlast_early = 0; wlast_early = 0; rlast_seen = 0; wlast_seen = 0; end
    endtask


    function automatic [31:0] ram_get(input integer r, input integer i);
`ifdef BYTE_LANE_RAM
        ram_get = r ? {u_ram1.mem3[i], u_ram1.mem2[i], u_ram1.mem1[i], u_ram1.mem0[i]}
                    : {u_ram0.mem3[i], u_ram0.mem2[i], u_ram0.mem1[i], u_ram0.mem0[i]};
`else
        ram_get = r ? u_ram1.mem[i] : u_ram0.mem[i];
`endif
    endfunction
    task automatic ram_set(input integer r, input integer i, input [31:0] v);
`ifdef BYTE_LANE_RAM
        if (r) begin u_ram1.mem0[i] = v[7:0]; u_ram1.mem1[i] = v[15:8]; u_ram1.mem2[i] = v[23:16]; u_ram1.mem3[i] = v[31:24]; end
        else   begin u_ram0.mem0[i] = v[7:0]; u_ram0.mem1[i] = v[15:8]; u_ram0.mem2[i] = v[23:16]; u_ram0.mem3[i] = v[31:24]; end
`else
        if (r) u_ram1.mem[i] = v; else u_ram0.mem[i] = v;
`endif
    endtask

    integer lat;
    task single_read(input [31:0] addr, output [31:0] data);
        begin
            @(negedge clk); mem_addr = addr; mem_wen = 0; mem_req = 1;
`ifndef OLD_BUS
            mem_burst = 0;
`endif
            lat = 0;
            @(negedge clk);
            while (!mem_ready) begin @(negedge clk); lat = lat + 1; if (lat > 2000) begin $display("TIMEOUT single_read"); $finish; end end
            mem_req = 0;
            data = mem_rdata;
        end
    endtask
    task single_write(input [31:0] addr, input [31:0] data, input [3:0] strb);
        begin
            @(negedge clk); mem_addr = addr; mem_wdata = data; mem_wstrb = strb; mem_wen = 1; mem_req = 1;
`ifndef OLD_BUS
            mem_burst = 0;
`endif
            lat = 0;
            @(negedge clk);
            while (!mem_ready) begin @(negedge clk); lat = lat + 1; if (lat > 2000) begin $display("TIMEOUT single_write"); $finish; end end
            mem_req = 0; mem_wen = 0;
        end
    endtask

`ifndef OLD_BUS
    reg [31:0] beat_data [0:3];
    integer beat_n, beat_order_err, ready_gap_err;
    reg seen_last_beat;
    task burst_read(input [31:0] addr);
        integer guard;
        begin
            beat_n = 0; beat_order_err = 0; ready_gap_err = 0; seen_last_beat = 0;
            @(negedge clk); mem_addr = addr; mem_wen = 0; mem_burst = 1; mem_req = 1;
            @(negedge clk); mem_req = 0; mem_burst = 0;
            guard = 0;
            while (!mem_ready) begin
                if (mem_rvalid) begin
                    if (mem_rbeat != beat_n[1:0] || beat_n > 3) beat_order_err = beat_order_err + 1;
                    if (beat_n < 4) beat_data[beat_n] = mem_rdata;
                    beat_n = beat_n + 1;
                    seen_last_beat = (beat_n == 4);
                end else if (seen_last_beat) ready_gap_err = ready_gap_err + 1;
                @(negedge clk); guard = guard + 1;
                if (guard > 4000) begin $display("TIMEOUT burst_read"); $finish; end
            end
            if (mem_rvalid) beat_order_err = beat_order_err + 1;
        end
    endtask
    task posted_write(input [31:0] addr, input [127:0] line);
        integer guard;
        begin
            @(negedge clk); mem_addr = addr; mem_wline = line; mem_wen = 1; mem_burst = 1; mem_post = 1; mem_req = 1;
            @(negedge clk); mem_req = 0; mem_wen = 0; mem_burst = 0; mem_post = 0; mem_wline = 128'bx;
            guard = 0;
            while (!mem_ready) begin @(negedge clk); guard = guard + 1; if (guard > 4000) begin $display("TIMEOUT posted_write"); $finish; end end
        end
    endtask
    task wait_writes_done;
        integer guard;
        begin
            guard = 0;
            while (mem_wr_out) begin @(negedge clk); guard = guard + 1; if (guard > 4000) begin $display("TIMEOUT wr_out"); $finish; end end
        end
    endtask
    task burst_write(input [31:0] addr, input [127:0] line);
        integer guard;
        begin
            @(negedge clk); mem_addr = addr; mem_wline = line; mem_wen = 1; mem_burst = 1; mem_req = 1;
            @(negedge clk); mem_req = 0; mem_wen = 0; mem_burst = 0; mem_wline = 128'bx;
            guard = 0;
            while (!mem_ready) begin @(negedge clk); guard = guard + 1; if (guard > 4000) begin $display("TIMEOUT burst_write"); $finish; end end
        end
    endtask
`endif

    reg [31:0] rd;
    reg [127:0] line;
    reg [31:0] base;
    integer it, k;

    initial begin
        repeat (4) @(negedge clk); rstn = 1; repeat (2) @(negedge clk);

        ram_set(0, 16'h0040 >> 2, 32'hCAFE_F00D);
        single_read(32'h0000_0040, rd);
        $display("single read latency  = %0d cycles", lat);
        check(rd == 32'hCAFE_F00D, "single read data");
        check(lat == SINGLE_RD_CYCLES, "single read latency");
        single_write(32'h0000_0044, 32'h1234_5678, 4'hF);
        $display("single write latency = %0d cycles", lat);
        check(ram_get(0, 16'h0044 >> 2) == 32'h1234_5678, "single write data");
        check(lat == SINGLE_WR_CYCLES, "single write latency");
        single_write(32'h0000_0044, 32'hAABB_CCDD, 4'b0101);
        check(ram_get(0, 16'h0044 >> 2) == 32'h12BB_56DD, "single write strobes");

`ifndef OLD_BUS
        for (k = 0; k < 4; k = k + 1) ram_set(0, (16'h0100 >> 2) + k, 32'hA0A0_0000 + k);
        clear_counts;
        burst_read(32'h0000_0100);
        check(beat_n == 4, "burst read: four beats");
        check(beat_order_err == 0, "burst read: mem_rbeat counts 0..3");
        check(ready_gap_err == 0, "burst read: mem_ready right after last beat");
        for (k = 0; k < 4; k = k + 1) check(beat_data[k] == 32'hA0A0_0000 + k, "burst read: data in order");
        check(ar_hs == 1 && last_arlen == 8'd3, "burst read: one AR with ARLEN=3");
        check(rlast_seen == 1 && rlast_early == 0, "burst read: RLAST only on beat 3");

        clear_counts;
        burst_write(32'h0000_0200, {32'hD3D3_0003, 32'hD2D2_0002, 32'hD1D1_0001, 32'hD0D0_0000});
        check(ram_get(0, (16'h0200 >> 2) + 0) == 32'hD0D0_0000, "burst write: word 0");
        check(ram_get(0, (16'h0200 >> 2) + 1) == 32'hD1D1_0001, "burst write: word 1");
        check(ram_get(0, (16'h0200 >> 2) + 2) == 32'hD2D2_0002, "burst write: word 2");
        check(ram_get(0, (16'h0200 >> 2) + 3) == 32'hD3D3_0003, "burst write: word 3");
        check(ram_get(0, (16'h0200 >> 2) + 4) == 32'h0, "burst write: no fifth word");
        check(aw_hs == 1 && last_awlen == 8'd3, "burst write: one AW with AWLEN=3");
        check(wlast_seen == 1 && wlast_early == 0, "burst write: WLAST only on beat 3");
        check(b_cnt == 1, "burst write: one B");

        ram_set(1, 16'h0010 >> 2, 32'h5151_5151);
        burst_read(32'h0000_0100);
        single_read(32'h0001_0010, rd);
        check(rd == 32'h5151_5151, "single to slave 1 after burst to slave 0");
        burst_write(32'h0000_0300, {4{32'h7777_7777}});
        single_write(32'h0001_0020, 32'h0BAD_CAFE, 4'hF);
        check(ram_get(1, 16'h0020 >> 2) == 32'h0BAD_CAFE, "single write to slave 1 after burst write");
        check(ram_get(0, 16'h0020 >> 2) == 32'h0, "slave 0 untouched by slave-1 write");

        begin : posted
            integer t0, ser_cyc, post_cyc;
            reg [127:0] pl [0:7];
            for (k = 0; k < 8; k = k + 1) pl[k] = {$urandom, $urandom, $urandom, $urandom};
            t0 = $time;
            for (k = 0; k < 8; k = k + 1) burst_write(32'h0000_2000 + 16 * k, ~pl[k]);
            ser_cyc = ($time - t0) / 10;
            clear_counts; max_wr_outstanding = 0;
            t0 = $time;
            for (k = 0; k < 8; k = k + 1) posted_write(32'h0000_2000 + 16 * k, pl[k]);
            wait_writes_done;
            post_cyc = ($time - t0) / 10;
            $display("8 line writes: non-posted %0d cycles, posted %0d cycles (max %0d outstanding)", ser_cyc, post_cyc, max_wr_outstanding);
            check(aw_hs == 8 && b_cnt == 8 && wlast_seen == 8 && wlast_early == 0, "posted writes: eight AWs, Bs and WLASTs");
            check(post_cyc < ser_cyc, "posted writes are faster than non-posted ones");
            for (k = 0; k < 8; k = k + 1) begin
                burst_read(32'h0000_2000 + 16 * k);
                check(beat_data[0] == pl[k][31:0] && beat_data[3] == pl[k][127:96], "posted writes: data in memory");
            end
            posted_write(32'h0000_2400, {4{32'h5EED_0001}});
            single_read(32'h0000_2408, rd);
            check(rd == 32'h5EED_0001, "read after posted write returns the written data");
            stall_en = 1;
            clear_counts; max_wr_outstanding = 0;
            for (it = 0; it < 64; it = it + 1) begin
                pl[it % 8] = {$urandom, $urandom, $urandom, $urandom};
                posted_write(32'h0000_3000 + 16 * (it % 8), pl[it % 8]);
                if (it % 8 == 7) begin
                    for (k = 0; k < 8; k = k + 1) begin
                        burst_read(32'h0000_3000 + 16 * k);
                        check(beat_data[1] == pl[k][63:32] && beat_data[2] == pl[k][95:64], "stalled posted writes: data");
                    end
                end
            end
            check(max_wr_outstanding >= 2, "posted writes: a second write starts before the first B");
            for (it = 0; it < 16; it = it + 1) begin
                posted_write(32'h0000_2410, {4{32'h5EED_0002 + it}});
                posted_write(32'h0000_2420, {4{32'h5EED_0003 + it}});
                single_write(32'h0001_0040, 32'h0DD0_0001 + it, 4'hF);
                check(!mem_wr_out && t_aw1 > t_b0, "write to slave 1 waits for slave-0 posted Bs; non-posted returns after its B");
                check(ram_get(0, 16'h2420 >> 2) == 32'h5EED_0003 + it && ram_get(1, 16'h0040 >> 2) == 32'h0DD0_0001 + it,
                      "posted and cross-slave writes all land");
            end
            stall_en = 0;
            wait_writes_done;
            $display("posted under stalls: max %0d writes outstanding", max_wr_outstanding);
        end

        stall_en = 1;
        for (it = 0; it < 200; it = it + 1) begin
            base = 32'h0000_1000 + ((($urandom % 64)) << 4);
            line = {$urandom, $urandom, $urandom, $urandom};
            clear_counts;
            burst_write(base, line);
            check(aw_hs == 1 && b_cnt == 1 && wlast_seen == 1 && wlast_early == 0, "stalled burst write: one AW, one B, one WLAST");
            for (k = 0; k < 4; k = k + 1)
                check(ram_get(0, (base[15:0] >> 2) + k) == line[32*k +: 32], "stalled burst write: memory word");
            clear_counts;
            burst_read(base);
            check(beat_n == 4 && beat_order_err == 0 && ready_gap_err == 0, "stalled burst read: four ordered beats");
            check(ar_hs == 1 && rlast_seen == 1 && rlast_early == 0, "stalled burst read: one AR, one RLAST");
            for (k = 0; k < 4; k = k + 1)
                check(beat_data[k] == line[32*k +: 32], "stalled burst read: data word");
            single_write(base + 8, ~line[95:64], 4'hF);
            single_read(base + 8, rd);
            check(rd == ~line[95:64], "stalled single after burst");
        end
        stall_en = 0;
        $display("stall cycles: R=%0d W=%0d B=%0d", stall_r, stall_w, stall_b);
        check(stall_r > 100 && stall_w > 100 && stall_b > 50, "random stalls actually exercised");
        repeat (4) @(negedge clk);
        $display("perf taps: %0d mismatching cycles, most writes in flight %0d, %0d held-request cycles",
                 pf_bad, pf_max_wr, pf_waits);
        check(pf_bad == 0, "perf taps: in-flight writes and single read match the bus every cycle");
        check(pf_max_wr >= 2, "perf taps: several posted writes measured in flight");
        check(pf_rd_starts == pf_ar_new && pf_wr_starts == pf_aw_new, "perf taps: one start per AR/AW");
        check(pf_waits > 0, "perf taps: a held single-port request was measured");
`endif

        if (errors == 0) $display("PASS: axi burst bus (%0d checks)", checks);
        else $display("SOME TESTS FAILED: %0d of %0d checks", errors, checks);
        $finish;
    end

    initial begin #20000000; $display("TIMEOUT"); $finish; end
endmodule
