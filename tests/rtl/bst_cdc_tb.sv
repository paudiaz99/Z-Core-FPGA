`timescale 1ns/1ps
module bst_cdc_tb;
    reg clk_s = 0, clk_m = 0, rst_n = 0;
    always #10 clk_s = ~clk_s;
    always #4.85 clk_m = ~clk_m;
    reg [1:0] rst_m_sync = 0;
    always @(posedge clk_m or negedge rst_n)
        if (!rst_n) rst_m_sync <= 0; else rst_m_sync <= {rst_m_sync[0], 1'b1};
    wire rst_m_n = rst_m_sync[1];

    integer checks = 0, errors = 0;
    task check(input cond, input [1023:0] msg);
        begin
            checks = checks + 1;
            if (!cond) begin errors = errors + 1; $display("  [FAIL] %0s (t=%0t)", msg, $time); end
        end
    endtask

    reg [31:0] mem [0:4095];

    reg  [25:0] s_awaddr = 0, s_araddr = 0;
    reg  [7:0]  s_awlen = 0, s_arlen = 0;
    reg         s_awvalid = 0, s_wvalid = 0, s_wlast = 0, s_bready = 0, s_arvalid = 0, s_rready = 0;
    reg  [31:0] s_wdata = 0;
    wire        s_awready, s_wready, s_bvalid, s_arready, s_rvalid, s_rlast;
    wire [1:0]  s_bresp, s_rresp;
    wire [31:0] s_rdata;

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

    reg [1:0] lcd_sd_out = 0;
    always @(posedge clk_s)
        if (!rst_n || !h_link) lcd_sd_out <= 2'd0;
        else lcd_sd_out <= lcd_sd_out + {1'b0, lcd_ack} - {1'b0, lcd_done};
    wire sd_full = cpu_req && !cpu_ack && h_busy;
    wire sd_lcd  = cpu_req && !cpu_ack && (lcd_sd_out != 2'd0 || (cpu_busy && !h_busy));
    integer sd_full_n = 0, sd_lcd_n = 0, sd_full_lcd = 0, sd_lcd_lcd = 0, sd_full_only = 0;
    always @(posedge clk_s) if (rst_n) begin
        sd_full_n = sd_full_n + sd_full;
        sd_lcd_n  = sd_lcd_n + sd_lcd;
        if (lcd_en) begin sd_full_lcd = sd_full_lcd + sd_full; sd_lcd_lcd = sd_lcd_lcd + sd_lcd; end
        if (sd_full && !sd_lcd) sd_full_only = sd_full_only + 1;
    end

    axi_bst_adapter #(.WRITE_BURSTS(1)) adapter (
        .clk(clk_s), .rst_n(rst_n),
        .s_awaddr(s_awaddr), .s_awlen(s_awlen), .s_awvalid(s_awvalid), .s_awready(s_awready),
        .s_wdata(s_wdata), .s_wstrb(4'hF), .s_wlast(s_wlast), .s_wvalid(s_wvalid), .s_wready(s_wready),
        .s_bresp(s_bresp), .s_bvalid(s_bvalid), .s_bready(s_bready),
        .s_araddr(s_araddr), .s_arlen(s_arlen), .s_arvalid(s_arvalid), .s_arready(s_arready),
        .s_rdata(s_rdata), .s_rresp(s_rresp), .s_rlast(s_rlast), .s_rvalid(s_rvalid), .s_rready(s_rready),
        .m_awaddr(), .m_awvalid(), .m_awready(1'b0), .m_wdata(), .m_wstrb(), .m_wvalid(), .m_wready(1'b0),
        .m_bresp(2'b00), .m_bvalid(1'b0), .m_bready(),
        .m_araddr(), .m_arvalid(), .m_arready(1'b0), .m_rdata(32'b0), .m_rresp(2'b00), .m_rvalid(1'b0), .m_rready(),
        .h_req(cpu_req), .h_we(cpu_we), .h_lenm1(cpu_lenm1), .h_addr(cpu_addr), .h_wdata(cpu_wdata),
        .h_ack(cpu_ack), .h_done(cpu_done), .h_rdata(cpu_rdata), .h_error(cpu_error), .h_busy(cpu_busy), .h_link(h_link)
    );

    bst_arb2 arb (
        .clk(clk_s), .rst_n(rst_n),
        .a_req(cpu_req), .a_we(cpu_we), .a_lenm1(cpu_lenm1), .a_addr(cpu_addr), .a_wdata(cpu_wdata),
        .a_ack(cpu_ack), .a_done(cpu_done), .a_rdata(cpu_rdata), .a_error(cpu_error), .a_busy(cpu_busy), .a_fault(cpu_fault),
        .b_req(lcd_req), .b_we(1'b0), .b_lenm1(2'd3), .b_addr(lcd_addr), .b_wdata(128'b0),
        .b_ack(lcd_ack), .b_done(lcd_done), .b_rdata(lcd_rdata), .b_error(lcd_error), .b_busy(lcd_busy), .b_fault(lcd_fault),
        .h_req(h_req), .h_we(h_we), .h_lenm1(h_lenm1), .h_addr(h_addr), .h_wdata(h_wdata),
        .h_ack(h_ack), .h_done(h_done), .h_rdata(h_rdata), .h_error(h_error),
        .h_busy(h_busy), .h_fault(h_fault), .h_link(h_link)
    );

    bst_cdc cdc (
        .clk_s(clk_s), .rst_s_n(rst_n), .clk_m(clk_m), .rst_m_n(rst_m_n), .rst_epoch_n(rst_m_n),
        .h_req(h_req), .h_we(h_we), .h_lenm1(h_lenm1), .h_addr(h_addr), .h_wdata(h_wdata),
        .h_ack(h_ack), .h_done(h_done), .h_rdata(h_rdata), .h_error(h_error), .h_busy(h_busy), .h_fault(h_fault), .h_link(h_link),
        .c_req(c_req), .c_we(c_we), .c_lenm1(c_lenm1), .c_addr(c_addr), .c_wdata(c_wdata),
        .c_ack(c_ack), .c_rdata(c_rdata), .c_done(c_done), .c_error(1'b0)
    );

    reg         e_busy = 0;
    reg  [6:0]  e_left = 0;
    reg  [25:0] e_addr;
    reg         e_we;
    reg  [127:0] e_wd;
    integer     e_starts = 0, e_double = 0;
    always @(posedge clk_m) begin
        c_ack <= 0; c_done <= 0;
        if (!e_busy) begin
            if (c_req && rst_m_n) begin
                e_busy <= 1; e_addr <= c_addr; e_we <= c_we; e_wd <= c_wdata;
                e_left <= 36 + ($urandom % 9);
                c_ack <= 1; e_starts = e_starts + 1;
            end
        end else if (e_left != 0) e_left <= e_left - 1;
        else begin
            e_busy <= 0; c_done <= 1;
            if (e_we) begin
                mem[e_addr[13:2]] <= e_wd[31:0];   mem[e_addr[13:2]+1] <= e_wd[63:32];
                mem[e_addr[13:2]+2] <= e_wd[95:64]; mem[e_addr[13:2]+3] <= e_wd[127:96];
            end else
                c_rdata <= {mem[e_addr[13:2]+3], mem[e_addr[13:2]+2], mem[e_addr[13:2]+1], mem[e_addr[13:2]]};
        end
        if (c_done && c_req) e_double = e_double + 1;
    end

    integer c_unstable = 0;
    reg     c_req_q = 0;
    reg [25:0] c_addr_q;
    reg     c_we_q;
    always @(posedge clk_m) begin
        if (c_req_q && c_req && !c_ack && (c_addr !== c_addr_q || c_we !== c_we_q)) c_unstable = c_unstable + 1;
        c_req_q <= c_req && !(e_busy == 0 && c_req);
        c_addr_q <= c_addr; c_we_q <= c_we;
    end

    integer no_buffer = 0;
    always @(posedge clk_s)
        if (adapter.r_done && adapter.bb_v && !adapter.beat_last && adapter.nb_v) no_buffer = no_buffer + 1;

    integer caps = 0, rearm_bad = 0, lcd_served = 0, lcd_bad = 0;
    reg     h_req_q = 0;
    always @(posedge clk_s) begin
        if (h_req && h_ack) caps = caps + 1;
        h_req_q <= h_req && h_ack;
        if (h_req_q && h_req && h_ack) rearm_bad = rearm_bad + 1;
    end

    reg       lcd_en = 0;
    reg [1:0] lcd_st = 0;
    reg [5:0] lcd_gap = 0;
    reg [25:0] lcd_next = 26'h8000;
    always @(posedge clk_s) begin
        case (lcd_st)
            2'd0: if (lcd_en && lcd_gap == 0 && !lcd_busy) begin lcd_req <= 1; lcd_addr <= lcd_next; lcd_st <= 1; end
                  else if (lcd_gap != 0) lcd_gap <= lcd_gap - 1;
            2'd1: if (lcd_ack) begin lcd_req <= 0; lcd_st <= 2; end
            2'd2: if (lcd_done) begin
                lcd_served = lcd_served + 1;
                if (lcd_rdata !== {mem[lcd_addr[13:2]+3], mem[lcd_addr[13:2]+2], mem[lcd_addr[13:2]+1], mem[lcd_addr[13:2]]})
                    lcd_bad = lcd_bad + 1;
                lcd_next <= 26'h8000 + ((lcd_next + 16) & 26'h0FF0);
                lcd_gap <= $urandom % 8; lcd_st <= 0;
            end
            default: lcd_st <= 0;
        endcase
    end

    integer pl_bad, pl_cycles, pl_beats, pl_rlast_bad;
    task axi_read_lines(input integer n, input [25:0] base, input integer rand_ready, input integer serial);
        integer ar_i, t0, exp_line, exp_beat;
        reg hs_ar, hs_r;
        begin
            pl_bad = 0; pl_beats = 0; pl_rlast_bad = 0; ar_i = 0; t0 = $time;
            @(negedge clk_s);
            s_araddr = base; s_arlen = 3; s_arvalid = 1; s_rready = 1;
            while (pl_beats < 4 * n) begin
                #1;
                hs_ar = s_arvalid && s_arready;
                hs_r  = s_rvalid && s_rready;
                if (hs_r) begin
                    exp_line = pl_beats / 4; exp_beat = pl_beats % 4;
                    if (s_rdata !== mem[((base >> 2) + 4 * exp_line + exp_beat) & 4095]) pl_bad = pl_bad + 1;
                    if (s_rlast !== (exp_beat == 3)) pl_rlast_bad = pl_rlast_bad + 1;
                    pl_beats = pl_beats + 1;
                end
                @(negedge clk_s);
                if (hs_ar) begin
                    ar_i = ar_i + 1;
                    s_arvalid = 0;
                    if (ar_i < n) s_araddr = base + 16 * ar_i;
                end
                if (!s_arvalid && ar_i < n && (!serial || pl_beats == 4 * ar_i)) s_arvalid = 1;
                s_rready = rand_ready ? ($urandom % 4 != 0) : 1;
                if (($time - t0) > 2000000) begin $display("TIMEOUT read lines"); $finish; end
            end
            s_rready = 0; s_arvalid = 0;
            pl_cycles = ($time - t0) / 20;
        end
    endtask
    integer pw_cycles, pw_b;
    task axi_write_lines(input integer n, input [25:0] base, input [31:0] seed);
        integer aw_i, w_k, t0;
        reg hs_aw, hs_w, hs_b;
        begin
            aw_i = 0; w_k = 0; pw_b = 0; t0 = $time;
            @(negedge clk_s);
            s_awaddr = base; s_awlen = 3; s_awvalid = 1;
            s_wdata = seed; s_wvalid = 1; s_wlast = 0; s_bready = 1;
            while (pw_b < n) begin
                #1;
                hs_aw = s_awvalid && s_awready;
                hs_w  = s_wvalid && s_wready;
                hs_b  = s_bvalid && s_bready;
                @(negedge clk_s);
                if (hs_aw) s_awvalid = 0;
                if (hs_b) pw_b = pw_b + 1;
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
                if (($time - t0) > 2000000) begin $display("TIMEOUT write lines"); $finish; end
            end
            s_bready = 0; s_wvalid = 0; s_awvalid = 0;
            pw_cycles = ($time - t0) / 20;
        end
    endtask

    integer i, k, bad, ser;
    initial begin
        for (i = 0; i < 4096; i = i + 1) mem[i] = 32'h5A00_0000 + i;
        repeat (6) @(negedge clk_s); rst_n = 1; repeat (10) @(negedge clk_s);

        axi_read_lines(16, 26'h0100, 0, 1);
        check(pl_bad == 0 && pl_rlast_bad == 0, "serial line reads: data and RLAST");
        ser = pl_cycles;
        axi_read_lines(16, 26'h0100, 0, 0);
        check(pl_bad == 0 && pl_rlast_bad == 0, "back-to-back line reads: data and RLAST");
        $display("16 line reads: serial %0d cycles (%0d/line), back-to-back %0d cycles (%0d/line)",
                 ser, ser / 16, pl_cycles, pl_cycles / 16);

        axi_write_lines(16, 26'h0800, 32'hC100_0000);
        bad = 0;
        for (k = 0; k < 64; k = k + 1) if (mem[512 + k] !== 32'hC100_0000 + k) bad = bad + 1;
        check(bad == 0, "back-to-back line writes land in order");
        $display("16 line writes: %0d cycles (%0d/line)", pw_cycles, pw_cycles / 16);
        axi_read_lines(16, 26'h0800, 1, 0);
        check(pl_bad == 0, "reads after writes return the written data");

        axi_read_lines(64, 26'h1000, 1, 0);
        check(pl_bad == 0 && pl_rlast_bad == 0, "64 line reads under random RREADY");

        lcd_en = 1;
        axi_read_lines(64, 26'h2000, 1, 0);
        check(pl_bad == 0 && pl_rlast_bad == 0, "CPU line reads correct under LCD contention");
        axi_write_lines(32, 26'h3000, 32'hD200_0000);
        axi_read_lines(32, 26'h3000, 1, 0);
        check(pl_bad == 0, "CPU writes then reads correct under LCD contention");
        lcd_en = 0;
        repeat (200) @(negedge clk_s);
        check(lcd_bad == 0, "every LCD line read correct");
        check(lcd_served >= 40, "LCD host not starved by CPU streams");
        $display("LCD lines served under CPU load: %0d", lcd_served);

        check(e_starts == caps, "every captured request starts the engine exactly once");
        check(e_double == 0, "no request shown to the engine in its done cycle");
        check(rearm_bad == 0, "the request drops between captured transactions");
        check(no_buffer == 0, "every read response finds a free line buffer");
        check(c_unstable == 0, "a waiting engine request holds steady until its ack");
        $display("captures=%0d engine starts=%0d", caps, e_starts);

        $display("CPU wait cycles: queue full %0d, LCD request in the queue %0d (LCD phase %0d / %0d), full with CPU requests only %0d",
                 sd_full_n, sd_lcd_n, sd_full_lcd, sd_lcd_lcd, sd_full_only);
        check(sd_full_n > 0, "perf tap: CPU request waits on a full queue");
        check(sd_lcd_lcd > 0 && sd_lcd_n <= sd_lcd_lcd + 8, "perf tap: LCD waits occur while the LCD host runs");
        check(sd_lcd_lcd >= sd_full_lcd / 2, "perf tap: under LCD load most full-queue waits involve an LCD request");

        if (errors == 0) $display("BST_CDC_OK (%0d checks)", checks);
        else $display("[FAIL] %0d of %0d checks", errors, checks);
        $finish;
    end
    initial begin #40000000; $display("TIMEOUT"); $finish; end
endmodule
