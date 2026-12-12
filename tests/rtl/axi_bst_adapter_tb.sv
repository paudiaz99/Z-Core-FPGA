`timescale 1ns/1ps
module axi_bst_adapter_tb;
    reg clk = 0, rst_n = 0;
    always #10 clk = ~clk;

    integer checks = 0, errors = 0;
    task check(input cond, input [1023:0] msg);
        begin
            checks = checks + 1;
            if (!cond) begin errors = errors + 1; $display("  [FAIL] %0s (t=%0t)", msg, $time); end
        end
    endtask

    reg  [25:0] s_awaddr = 0, s_araddr = 0;
    reg  [7:0]  s_awlen = 0, s_arlen = 0;
    reg         s_awvalid = 0, s_wvalid = 0, s_wlast = 0, s_bready = 0, s_arvalid = 0, s_rready = 0;
    reg  [31:0] s_wdata = 0;
    reg  [3:0]  s_wstrb = 4'hF;
    wire        s_awready, s_wready, s_bvalid, s_arready, s_rvalid, s_rlast;
    wire [1:0]  s_bresp, s_rresp;
    wire [31:0] s_rdata;

    wire [25:0] l_awaddr, l_araddr;
    wire        l_awvalid, l_wvalid, l_bready, l_arvalid, l_rready;
    wire [31:0] l_wdata;
    wire [3:0]  l_wstrb;
    reg         l_awready = 0, l_wready = 0, l_bvalid = 0, l_arready = 0, l_rvalid = 0;
    reg  [31:0] l_rdata = 0;
    reg  [31:0] lite_mem [0:255];
    integer lite_reads = 0, lite_writes = 0;
    always @(posedge clk) begin
        l_arready <= 0; l_awready <= 0; l_wready <= 0;
        if (l_arvalid && !l_arready && !l_rvalid) begin
            l_arready <= 1; l_rvalid <= 1; l_rdata <= lite_mem[l_araddr[9:2]]; lite_reads = lite_reads + 1;
        end else if (l_rvalid && l_rready) l_rvalid <= 0;
        if (l_awvalid && l_wvalid && !l_awready && !l_bvalid) begin
            l_awready <= 1; l_wready <= 1; l_bvalid <= 1; lite_mem[l_awaddr[9:2]] <= l_wdata; lite_writes = lite_writes + 1;
        end else if (l_bvalid && l_bready) l_bvalid <= 0;
    end

    reg         lcd_req = 0;
    wire        lcd_ack, lcd_done, lcd_error, lcd_busy, lcd_fault;
    wire [127:0] lcd_rdata;

    wire         cpu_req, cpu_we, cpu_ack, cpu_done, cpu_error, cpu_busy, cpu_fault;
    wire [1:0]   cpu_lenm1;
    wire [25:0]  cpu_addr;
    wire [127:0] cpu_wdata, cpu_rdata;

    wire         d_req, d_we;
    wire [1:0]   d_lenm1;
    wire [25:0]  d_addr;
    wire [127:0] d_wdata;
    reg          d_done = 0, d_error = 0;
    reg  [127:0] d_rdata = 0;
    reg          armed = 1;
    reg          inject_error = 0;
    reg  [31:0]  bst_mem [0:1023];
    integer      bst_cnt = 0, rearm_violations = 0, max_queued = 0;
    reg  [25:0]  qa [0:1];
    reg          qw [0:1];
    reg  [127:0] qd [0:1];
    reg          q_wp = 0, q_rp = 0;
    reg  [1:0]   q_n = 0;
    integer      q_lat = 0;
    wire         d_full = (q_n == 2'd2);
    wire         d_cap  = d_req && armed && !d_full;
    reg          d_ack  = 0;
    wire         d_busy = d_full;
    always @(posedge clk) begin
        d_done <= 0;
        d_ack <= d_cap;
        if (!d_req) armed <= 1;
        if (d_req && !armed && !d_ack) rearm_violations = rearm_violations + 1;
        if (d_cap) begin
            qa[q_wp] <= d_addr; qw[q_wp] <= d_we; qd[q_wp] <= d_wdata; q_wp <= ~q_wp; armed <= 0;
            bst_cnt = bst_cnt + 1;
        end
        if (q_n != 0 && !d_done) begin
            if (q_lat > 0) q_lat <= q_lat - 1;
            else begin
                d_done <= 1; d_error <= inject_error; q_rp <= ~q_rp;
                q_lat <= 3 + ($urandom % 6);
                if (qw[q_rp]) begin
                    bst_mem[qa[q_rp][11:2]] <= qd[q_rp][31:0];   bst_mem[qa[q_rp][11:2]+1] <= qd[q_rp][63:32];
                    bst_mem[qa[q_rp][11:2]+2] <= qd[q_rp][95:64]; bst_mem[qa[q_rp][11:2]+3] <= qd[q_rp][127:96];
                end else
                    d_rdata <= {bst_mem[qa[q_rp][11:2]+3], bst_mem[qa[q_rp][11:2]+2], bst_mem[qa[q_rp][11:2]+1], bst_mem[qa[q_rp][11:2]]};
            end
        end
        case ({d_cap, q_n != 0 && !d_done && q_lat == 0})
            2'b10: q_n <= q_n + 2'd1;
            2'b01: q_n <= q_n - 2'd1;
            default: ;
        endcase
        if (q_n > max_queued) max_queued = q_n;
    end

`ifdef SPLIT_WRITES
    localparam WB = 0;
`else
    localparam WB = 1;
`endif
    axi_bst_adapter #(.WRITE_BURSTS(WB)) adapter (
        .clk(clk), .rst_n(rst_n),
        .s_awaddr(s_awaddr), .s_awlen(s_awlen), .s_awvalid(s_awvalid), .s_awready(s_awready),
        .s_wdata(s_wdata), .s_wstrb(s_wstrb), .s_wlast(s_wlast), .s_wvalid(s_wvalid), .s_wready(s_wready),
        .s_bresp(s_bresp), .s_bvalid(s_bvalid), .s_bready(s_bready),
        .s_araddr(s_araddr), .s_arlen(s_arlen), .s_arvalid(s_arvalid), .s_arready(s_arready),
        .s_rdata(s_rdata), .s_rresp(s_rresp), .s_rlast(s_rlast), .s_rvalid(s_rvalid), .s_rready(s_rready),
        .m_awaddr(l_awaddr), .m_awvalid(l_awvalid), .m_awready(l_awready),
        .m_wdata(l_wdata), .m_wstrb(l_wstrb), .m_wvalid(l_wvalid), .m_wready(l_wready),
        .m_bresp(2'b00), .m_bvalid(l_bvalid), .m_bready(l_bready),
        .m_araddr(l_araddr), .m_arvalid(l_arvalid), .m_arready(l_arready),
        .m_rdata(l_rdata), .m_rresp(2'b00), .m_rvalid(l_rvalid), .m_rready(l_rready),
        .h_req(cpu_req), .h_we(cpu_we), .h_lenm1(cpu_lenm1), .h_addr(cpu_addr), .h_wdata(cpu_wdata),
        .h_ack(cpu_ack), .h_done(cpu_done), .h_rdata(cpu_rdata), .h_error(cpu_error), .h_busy(cpu_busy), .h_link(1'b1)
    );

    bst_arb2 arb (
        .clk(clk), .rst_n(rst_n),
        .a_req(cpu_req), .a_we(cpu_we), .a_lenm1(cpu_lenm1), .a_addr(cpu_addr), .a_wdata(cpu_wdata),
        .a_ack(cpu_ack), .a_done(cpu_done), .a_rdata(cpu_rdata), .a_error(cpu_error), .a_busy(cpu_busy), .a_fault(cpu_fault),
        .b_req(lcd_req), .b_we(1'b0), .b_lenm1(2'd3), .b_addr(26'h200), .b_wdata(128'b0),
        .b_ack(lcd_ack), .b_done(lcd_done), .b_rdata(lcd_rdata), .b_error(lcd_error), .b_busy(lcd_busy), .b_fault(lcd_fault),
        .h_req(d_req), .h_we(d_we), .h_lenm1(d_lenm1), .h_addr(d_addr), .h_wdata(d_wdata),
        .h_ack(d_ack), .h_done(d_done), .h_rdata(d_rdata), .h_error(d_error),
        .h_busy(d_busy), .h_fault(1'b0), .h_link(1'b1)
    );

    reg [31:0] beats [0:3];
    reg [1:0]  last_resp;
    integer nb, rlast_bad;
    task axi_read(input [25:0] a, input [7:0] len);
        integer g;
        reg hs_ar;
        begin
            nb = 0; rlast_bad = 0; g = 0;
            @(negedge clk); s_araddr = a; s_arlen = len; s_arvalid = 1; s_rready = 1;
            while (nb <= len) begin
                #1;
                hs_ar = s_arvalid && s_arready;
                if (s_rvalid && s_rready) begin
                    beats[nb] = s_rdata; last_resp = s_rresp;
                    if (s_rlast !== (nb == len)) rlast_bad = rlast_bad + 1;
                    nb = nb + 1;
                end
                @(negedge clk);
                if (hs_ar) s_arvalid = 0;
                g = g + 1; if (g > 2000) begin $display("TIMEOUT r"); $finish; end
            end
            s_rready = 0; s_arvalid = 0;
        end
    endtask
    task axi_write(input [25:0] a, input [7:0] len, input [127:0] line);
        integer g, k;
        reg hs_aw, hs_w, hs_b, done_b;
        begin
            @(negedge clk); s_awaddr = a; s_awlen = len; s_awvalid = 1;
            k = 0; s_wdata = line[31:0]; s_wvalid = 1; s_wlast = (len == 0); s_bready = 1;
            g = 0; done_b = 0;
            while (!done_b) begin
                #1;
                hs_aw = s_awvalid && s_awready;
                hs_w  = s_wvalid && s_wready;
                hs_b  = s_bvalid && s_bready;
                if (hs_b) last_resp = s_bresp;
                @(negedge clk);
                if (hs_aw) s_awvalid = 0;
                if (hs_w) begin
                    k = k + 1;
                    if (k > len) s_wvalid = 0;
                    else begin s_wdata = line[32*k +: 32]; s_wlast = (k == len); end
                end
                if (hs_b) done_b = 1;
                g = g + 1; if (g > 4000) begin $display("TIMEOUT w"); $finish; end
            end
            s_bready = 0;
        end
    endtask

    integer pl_bad, pl_cycles, pl_beats, pl_rlast_bad, pl_max_ahead;
    reg     pl_rand;
    task axi_read_pipelined(input integer n, input [25:0] base, input integer rand_ready);
        integer ar_i, t0, exp_line, exp_beat;
        reg hs_ar, hs_r;
        begin
            pl_bad = 0; pl_beats = 0; pl_rlast_bad = 0; pl_max_ahead = 0;
            ar_i = 0; t0 = $time;
            @(negedge clk);
            s_araddr = base; s_arlen = 3; s_arvalid = 1;
            s_rready = 1;
            while (pl_beats < 4 * n) begin
                #1;
                hs_ar = s_arvalid && s_arready;
                hs_r  = s_rvalid && s_rready;
                if (hs_r) begin
                    exp_line = pl_beats / 4; exp_beat = pl_beats % 4;
                    if (s_rdata !== bst_mem[(base >> 2) + 4 * exp_line + exp_beat]) pl_bad = pl_bad + 1;
                    if (s_rlast !== (exp_beat == 3)) pl_rlast_bad = pl_rlast_bad + 1;
                    pl_beats = pl_beats + 1;
                end
                @(negedge clk);
                if (hs_ar) begin
                    ar_i = ar_i + 1;
                    if (ar_i - pl_beats / 4 > pl_max_ahead) pl_max_ahead = ar_i - pl_beats / 4;
                    if (ar_i < n) s_araddr = base + 16 * ar_i;
                    else s_arvalid = 0;
                end
                s_rready = rand_ready ? ($urandom % 4 != 0) : 1;
                if (($time - t0) > 200000) begin $display("TIMEOUT pipelined read"); $finish; end
            end
            s_rready = 0; s_arvalid = 0;
            pl_cycles = ($time - t0) / 20;
        end
    endtask

    integer pw_cycles, pw_max_out, pw_b;
    task axi_write_pipelined(input integer n, input [25:0] base, input [31:0] seed);
        integer aw_i, w_k, t0, outst;
        reg hs_aw, hs_w, hs_b;
        begin
            aw_i = 0; w_k = 0; pw_b = 0; pw_max_out = 0; outst = 0; t0 = $time;
            @(negedge clk);
            s_awaddr = base; s_awlen = 3; s_awvalid = 1;
            s_wdata = seed; s_wvalid = 1; s_wlast = 0; s_bready = 1;
            while (pw_b < n) begin
                #1;
                hs_aw = s_awvalid && s_awready;
                hs_w  = s_wvalid && s_wready;
                hs_b  = s_bvalid && s_bready;
                @(negedge clk);
                if (hs_aw) begin s_awvalid = 0; outst = outst + 1; if (outst > pw_max_out) pw_max_out = outst; end
                if (hs_b) begin pw_b = pw_b + 1; outst = outst - 1; end
                if (hs_w) begin
                    w_k = w_k + 1;
                    if (w_k % 4 == 0) begin
                        aw_i = aw_i + 1;
                        if (aw_i < n) begin
                            s_awaddr = base + 16 * aw_i; s_awvalid = 1;
                            s_wdata = seed + 4 * aw_i; s_wlast = 0;
                        end else s_wvalid = 0;
                    end else begin
                        s_wdata = seed + 4 * aw_i + (w_k % 4); s_wlast = (w_k % 4 == 3);
                    end
                end
                if (($time - t0) > 400000) begin $display("TIMEOUT pipelined write"); $finish; end
            end
            s_bready = 0; s_wvalid = 0; s_awvalid = 0;
            pw_cycles = ($time - t0) / 20;
        end
    endtask

    integer i, lcd_served, cpu_served, rounds, k, serial_cycles, t_ser, bad;
    initial begin
        for (i = 0; i < 1024; i = i + 1) bst_mem[i] = 32'hB000_0000 + i;
        for (i = 0; i < 256; i = i + 1) lite_mem[i] = 32'h1000_0000 + i;
        repeat (4) @(negedge clk); rst_n = 1; repeat (2) @(negedge clk);

        axi_read(26'h040, 0);
        check(beats[0] == 32'h1000_0010 && lite_reads == 1 && bst_cnt == 0, "single read uses the Lite port");
        check(rlast_bad == 0, "single read RLAST");
        axi_write(26'h044, 0, {96'h0, 32'hCAFE_0001});
        check(lite_mem[17] == 32'hCAFE_0001 && lite_writes == 1 && bst_cnt == 0, "single write uses the Lite port");

        axi_read(26'h100, 3);
        check(bst_cnt == 1, "line read is one burst-engine request");
        for (k = 0; k < 4; k = k + 1) check(beats[k] == 32'hB000_0040 + k, "line read beats in order");
        check(rlast_bad == 0 && last_resp == 2'b00, "line read RLAST on beat 3, OKAY");

        if (WB) begin
            axi_write(26'h200, 3, {32'hD3, 32'hD2, 32'hD1, 32'hD0});
            check(bst_cnt == 2, "line write is one burst-engine request");
            check(bst_mem[128] == 32'hD0 && bst_mem[129] == 32'hD1 && bst_mem[130] == 32'hD2 && bst_mem[131] == 32'hD3,
                  "line write delivers all four words");
            check(last_resp == 2'b00, "line write OKAY");
        end else begin
            axi_write(26'h80, 3, {32'hD3, 32'hD2, 32'hD1, 32'hD0});
            check(bst_cnt == 1 && lite_writes == 5, "split line write is four Lite writes");
            check(lite_mem[32] == 32'hD0 && lite_mem[33] == 32'hD1 && lite_mem[34] == 32'hD2 && lite_mem[35] == 32'hD3,
                  "split line write delivers all four words");
            check(last_resp == 2'b00, "split line write OKAY");
        end

        inject_error = 1;
        axi_read(26'h300, 3);
        check(last_resp == 2'b10, "burst error gives SLVERR on read");
        if (WB) begin
            axi_write(26'h300, 3, 128'h1);
            check(last_resp == 2'b10, "burst error gives SLVERR on write");
        end
        inject_error = 0;

        t_ser = $time;
        for (rounds = 0; rounds < 8; rounds = rounds + 1) axi_read(26'h100 + 16 * rounds, 3);
        serial_cycles = ($time - t_ser) / 20;
        axi_read_pipelined(8, 26'h100, 0);
        check(pl_bad == 0 && pl_rlast_bad == 0, "pipelined line reads return every beat in order");
        check(pl_max_ahead >= 2, "a second line read is accepted before the first finishes");
        check(pl_cycles < serial_cycles, "pipelined line reads are faster than serial ones");
        $display("8 line reads: serial %0d cycles, pipelined %0d cycles", serial_cycles, pl_cycles);
        axi_read_pipelined(64, 26'h000, 1);
        check(pl_bad == 0 && pl_rlast_bad == 0, "pipelined line reads under random RREADY stay in order");
        axi_read(26'h048, 0);
        check(beats[0] == 32'h1000_0012, "single read after pipelined reads");
        if (WB) begin
            axi_write(26'h210, 3, {32'hE3, 32'hE2, 32'hE1, 32'hE0});
            check(bst_mem[132] == 32'hE0 && bst_mem[135] == 32'hE3, "line write after pipelined reads");
        end
        axi_read_pipelined(4, 26'h100, 1);
        check(pl_bad == 0, "pipelined reads after a line write");

        if (WB) begin
            t_ser = $time;
            for (rounds = 0; rounds < 8; rounds = rounds + 1)
                axi_write(26'h400 + 16 * rounds, 3, {4{32'hA000_0000 + 32'(rounds)}});
            serial_cycles = ($time - t_ser) / 20;
            axi_write_pipelined(8, 26'h400, 32'hC000_0000);
            bad = 0;
            for (k = 0; k < 32; k = k + 1) if (bst_mem[256 + k] !== 32'hC000_0000 + k) bad = bad + 1;
            check(bad == 0, "pipelined line writes land in order");
            check(pw_max_out >= 2, "a second line write is accepted before the first B");
            check(pw_cycles < serial_cycles, "pipelined line writes are faster than serial ones");
            $display("8 line writes: serial %0d cycles, pipelined %0d cycles", serial_cycles, pw_cycles);
            axi_read_pipelined(8, 26'h400, 1);
            check(pl_bad == 0, "line reads after pipelined writes return the written data");
        end

        lcd_served = 0; cpu_served = 0;
        fork
            begin : lcd_host
                forever begin
                    @(negedge clk);
                    if (!lcd_req && !lcd_busy) lcd_req = 1;
                    else if (lcd_req && lcd_ack) lcd_req = 0;
                end
            end
            begin : count_lcd
                forever begin @(posedge clk); if (lcd_done) lcd_served = lcd_served + 1; end
            end
            begin
                for (rounds = 0; rounds < 100; rounds = rounds + 1) begin
                    axi_read(26'h100 + 16 * (rounds % 8), 3);
                    if (beats[0] == 32'hB000_0040 + 4 * (rounds % 8)) cpu_served = cpu_served + 1;
                end
                disable lcd_host; disable count_lcd;
            end
        join
        lcd_req = 0;
        check(cpu_served == 100, "CPU line reads all correct under contention");
        check(lcd_served >= 50, "LCD host not starved");
        check(rearm_violations == 0, "downstream request drops between transactions");
        $display("contention: cpu=%0d lcd=%0d", cpu_served, lcd_served);

        lcd_served = 0;
        fork
            begin : lcd_host2
                forever begin
                    @(negedge clk);
                    if (!lcd_req && !lcd_busy) lcd_req = 1;
                    else if (lcd_req && lcd_ack) lcd_req = 0;
                end
            end
            begin : count_lcd2
                forever begin @(posedge clk); if (lcd_done) lcd_served = lcd_served + 1; end
            end
            begin
                axi_read_pipelined(100, 26'h000, 1);
                disable lcd_host2; disable count_lcd2;
            end
        join
        lcd_req = 0;
        check(pl_bad == 0 && pl_rlast_bad == 0, "pipelined CPU line reads correct under contention");
        check(lcd_served >= 50, "LCD host not starved by pipelined CPU reads");
        check(rearm_violations == 0, "downstream request drops between pipelined transactions");
        check(max_queued == 2, "two requests are queued at the host port together");
        $display("pipelined contention: lcd=%0d", lcd_served);

        if (errors == 0) $display("AXI_BST_ADAPTER_OK (%0d checks)", checks);
        else $display("[FAIL] %0d of %0d checks", errors, checks);
        $finish;
    end
    initial begin #4000000; $display("TIMEOUT"); $finish; end
endmodule
