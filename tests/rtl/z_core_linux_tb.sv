/*

Copyright (c) 2025 Pau Díaz Cuesta

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

*/

module z_core_linux_tb;

    parameter DATA_WIDTH = 32;
    parameter ADDR_WIDTH = 32;
    parameter STRB_WIDTH = (DATA_WIDTH/8);
    parameter INST_CACHE_DEPTH = 256;
    parameter DATA_CACHE_DEPTH = 256;
    parameter N_GPIO     = 64;


    reg clk = 0;
    reg rstn;

    integer test_count = 0;
    integer pass_count = 0;
    integer fail_count = 0;
    integer resets_done = 0;
    reg [4:0] current_state = 0;

    integer cycle_counter = 0;
    integer instr_counter = 0;
    integer total_cycles = 0;
    integer total_instrs = 0;
    integer total_memory_writes = 0;
    integer total_memory_reads = 0;

    reg [63:0] total_internal_cycles = 0;
    reg [63:0] total_internal_instrs = 0;
    reg [63:0] total_internal_cache_hits = 0;
    reg [63:0] total_internal_dcache_hits = 0;
    reg [63:0] total_internal_memory_writes = 0;
    reg [63:0] total_internal_memory_reads = 0;

    integer drain_fire_count = 0;
    integer drain_during_flush_count = 0;
    integer drain_during_div_count = 0;
    integer drain_during_full_count = 0;
    integer drain_during_pred_count = 0;
    integer wb_axi_complete_count = 0;
    integer wb_max_occupancy = 0;
    reg     wb_mon_clear = 1'b0;

    localparam [31:0] FENCE_MARKER_IR = 32'h05a00a13;
    integer fence_stall_cycles = 0;
    integer fence_marker_wb_count = -1;
    reg     fence_marker_seen = 1'b0;

    integer amo_store_miss_count = 0;


    localparam S_COUNT = 1;
    localparam M_COUNT = 4;
    localparam M_REGIONS = 1;

    localparam [M_COUNT*ADDR_WIDTH-1:0] M_BASE_ADDR = {
        32'h0400_2000,
        32'h0400_1000,
        32'h0400_0000,
        32'h0000_0000
    };

    localparam [M_COUNT*32-1:0] M_ADDR_WIDTH_CONF = {
        32'd12,
        32'd12,
        32'd12,
        32'd26
    };

    wire [S_COUNT*ADDR_WIDTH-1:0]  s_axil_awaddr;
    wire [2:0]                     s_axil_awid, s_axil_bid, s_axil_arid, s_axil_rid;
    wire [S_COUNT*3-1:0]           s_axil_awprot;
    wire [S_COUNT*8-1:0] s_axil_awlen;
    wire [S_COUNT-1:0]             s_axil_awvalid;
    wire [S_COUNT-1:0]             s_axil_awready;
    wire [S_COUNT*DATA_WIDTH-1:0]  s_axil_wdata;
    wire [S_COUNT*STRB_WIDTH-1:0]  s_axil_wstrb;
    wire [S_COUNT-1:0]             s_axil_wvalid;
    wire [S_COUNT-1:0]             s_axil_wready;
    wire [S_COUNT*2-1:0]           s_axil_bresp;
    wire [S_COUNT-1:0]             s_axil_bvalid;
    wire [S_COUNT-1:0]             s_axil_bready;
    wire [S_COUNT*ADDR_WIDTH-1:0]  s_axil_araddr;
    wire [S_COUNT*3-1:0]           s_axil_arprot;
    wire [S_COUNT*8-1:0] s_axil_arlen;
    wire [S_COUNT-1:0]             s_axil_arvalid;
    wire [S_COUNT-1:0]             s_axil_arready;
    wire [S_COUNT*DATA_WIDTH-1:0]  s_axil_rdata;
    wire [S_COUNT*2-1:0]           s_axil_rresp;
    wire [S_COUNT-1:0]             s_axil_rvalid;
    wire [S_COUNT-1:0]             s_axil_rready;

    wire [M_COUNT*ADDR_WIDTH-1:0]  m_axil_awaddr;
    wire [M_COUNT*3-1:0]           m_axil_awprot;
    wire [M_COUNT*8-1:0] m_axil_awlen;
    wire [M_COUNT-1:0]             m_axil_awvalid;
    wire [M_COUNT-1:0]             m_axil_awready;
    wire [M_COUNT*DATA_WIDTH-1:0]  m_axil_wdata;
    wire [M_COUNT*STRB_WIDTH-1:0]  m_axil_wstrb;
    wire [M_COUNT-1:0]             m_axil_wvalid;
    wire [M_COUNT-1:0]             m_axil_wready;
    wire [M_COUNT*2-1:0]           m_axil_bresp;
    wire [M_COUNT-1:0]             m_axil_bvalid;
    wire [M_COUNT-1:0]             m_axil_bready;
    wire [M_COUNT*ADDR_WIDTH-1:0]  m_axil_araddr;
    wire [M_COUNT*3-1:0]           m_axil_arprot;
    wire [M_COUNT*8-1:0] m_axil_arlen;
    wire [M_COUNT-1:0]             m_axil_arvalid;
    wire [M_COUNT-1:0]             m_axil_arready;
    wire [M_COUNT*DATA_WIDTH-1:0]  m_axil_rdata;
    wire [M_COUNT*2-1:0]           m_axil_rresp;
    wire [M_COUNT-1:0]             m_axil_rvalid;
    wire [M_COUNT-1:0]             m_axil_rready;

    wire [N_GPIO-1:0] gpio_wiring;
    reg  [N_GPIO-1:0] gpio_test_drive;
    reg  [N_GPIO-1:0] gpio_test_en;

    genvar gpio_idx;
    generate
        for (gpio_idx = 0; gpio_idx < N_GPIO; gpio_idx = gpio_idx + 1) begin : gpio_drivers
            assign gpio_wiring[gpio_idx] = gpio_test_en[gpio_idx] ? gpio_test_drive[gpio_idx] : 1'bz;
        end
    endgenerate

    axil_interconnect #(
        .S_COUNT(S_COUNT),
        .M_COUNT(M_COUNT),
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH),
        .STRB_WIDTH(STRB_WIDTH),
        .M_REGIONS(M_REGIONS),
        .M_BASE_ADDR(M_BASE_ADDR),
        .M_ADDR_WIDTH(M_ADDR_WIDTH_CONF)
    ) u_interconnect (
        .clk(clk),
        .rst(~rstn),

        .s_axil_awid(s_axil_awid),
        .s_axil_awaddr(s_axil_awaddr),
        .s_axil_awprot(s_axil_awprot), .s_axil_awlen(s_axil_awlen),
        .s_axil_awvalid(s_axil_awvalid),
        .s_axil_awready(s_axil_awready),
        .s_axil_wdata(s_axil_wdata),
        .s_axil_wstrb(s_axil_wstrb),
        .s_axil_wvalid(s_axil_wvalid),
        .s_axil_wready(s_axil_wready),
        .s_axil_bid(s_axil_bid),
        .s_axil_bresp(s_axil_bresp),
        .s_axil_bvalid(s_axil_bvalid),
        .s_axil_bready(s_axil_bready),
        .s_axil_arid(s_axil_arid),
        .s_axil_araddr(s_axil_araddr),
        .s_axil_arprot(s_axil_arprot), .s_axil_arlen(s_axil_arlen),
        .s_axil_arvalid(s_axil_arvalid),
        .s_axil_arready(s_axil_arready),
        .s_axil_rid(s_axil_rid),
        .s_axil_rdata(s_axil_rdata),
        .s_axil_rresp(s_axil_rresp),
        .s_axil_rvalid(s_axil_rvalid),
        .s_axil_rready(s_axil_rready),

        .m_axil_awaddr(m_axil_awaddr),
        .m_axil_awprot(m_axil_awprot), .m_axil_awlen(m_axil_awlen),
        .m_axil_awvalid(m_axil_awvalid),
        .m_axil_awready(m_axil_awready),
        .m_axil_wdata(m_axil_wdata),
        .m_axil_wstrb(m_axil_wstrb),
        .m_axil_wvalid(m_axil_wvalid),
        .m_axil_wready(m_axil_wready),
        .m_axil_bresp(m_axil_bresp),
        .m_axil_bvalid(m_axil_bvalid),
        .m_axil_bready(m_axil_bready),
        .m_axil_araddr(m_axil_araddr),
        .m_axil_arprot(m_axil_arprot), .m_axil_arlen(m_axil_arlen),
        .m_axil_arvalid(m_axil_arvalid),
        .m_axil_arready(m_axil_arready),
        .m_axil_rdata(m_axil_rdata),
        .m_axil_rresp(m_axil_rresp),
        .m_axil_rvalid(m_axil_rvalid),
        .m_axil_rready(m_axil_rready)
    );

    initial begin
        #5000000;
        $display("\n[ERROR] Simulation Timeout!");
        $finish;
    end

    reg timer_ext_event = 0;

    wire timer_irq_wire;


    z_core_control_u #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH),
        .STRB_WIDTH(STRB_WIDTH),
        .INST_CACHE_DEPTH(INST_CACHE_DEPTH),
        .DATA_CACHE_DEPTH(DATA_CACHE_DEPTH)
    ) uut (
        .clk(clk),
        .rstn(rstn),

        .m_axil_awid(s_axil_awid),
        .m_axil_awaddr(s_axil_awaddr),
        .m_axil_awprot(s_axil_awprot), .m_axil_awlen(s_axil_awlen),
        .m_axil_awvalid(s_axil_awvalid),
        .m_axil_awready(s_axil_awready),
        .m_axil_wdata(s_axil_wdata),
        .m_axil_wstrb(s_axil_wstrb),
        .m_axil_wvalid(s_axil_wvalid),
        .m_axil_wready(s_axil_wready),
        .m_axil_bid(s_axil_bid),
        .m_axil_bresp(s_axil_bresp),
        .m_axil_bvalid(s_axil_bvalid),
        .m_axil_bready(s_axil_bready),
        .m_axil_arid(s_axil_arid),
        .m_axil_araddr(s_axil_araddr),
        .m_axil_arprot(s_axil_arprot), .m_axil_arlen(s_axil_arlen),
        .m_axil_arvalid(s_axil_arvalid),
        .m_axil_arready(s_axil_arready),
        .m_axil_rid(s_axil_rid),
        .m_axil_rdata(s_axil_rdata),
        .m_axil_rresp(s_axil_rresp),
        .m_axil_rvalid(s_axil_rvalid),
        .m_axil_rready(s_axil_rready),

        .meip(1'b0),
        .mtip(timer_irq_wire),
        .msip(1'b0)
    );

    axil_ram #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(16),
        .STRB_WIDTH(STRB_WIDTH),
        .PIPELINE_OUTPUT(0)
    ) u_axil_ram (
        .clk(clk),
        .rstn(rstn),

        .s_axil_awaddr(m_axil_awaddr[0*ADDR_WIDTH +: 16]),
        .s_axil_awprot(m_axil_awprot[0*3 +: 3]), .s_axil_awlen(m_axil_awlen[0*8 +: 8]),
        .s_axil_awvalid(m_axil_awvalid[0]),
        .s_axil_awready(m_axil_awready[0]),
        .s_axil_wdata(m_axil_wdata[0*DATA_WIDTH +: DATA_WIDTH]),
        .s_axil_wstrb(m_axil_wstrb[0*STRB_WIDTH +: STRB_WIDTH]),
        .s_axil_wvalid(m_axil_wvalid[0]),
        .s_axil_wready(m_axil_wready[0]),
        .s_axil_bresp(m_axil_bresp[0*2 +: 2]),
        .s_axil_bvalid(m_axil_bvalid[0]),
        .s_axil_bready(m_axil_bready[0]),
        .s_axil_araddr(m_axil_araddr[0*ADDR_WIDTH +: 16]),
        .s_axil_arprot(m_axil_arprot[0*3 +: 3]), .s_axil_arlen(m_axil_arlen[0*8 +: 8]),
        .s_axil_arvalid(m_axil_arvalid[0]),
        .s_axil_arready(m_axil_arready[0]),
        .s_axil_rdata(m_axil_rdata[0*DATA_WIDTH +: DATA_WIDTH]),
        .s_axil_rresp(m_axil_rresp[0*2 +: 2]),
        .s_axil_rvalid(m_axil_rvalid[0]),
        .s_axil_rready(m_axil_rready[0])
    );

    wire uart_tx;
    reg  uart_rx_tb_drive;
    reg  uart_rx_tb_en;
    wire uart_rx;

    assign uart_rx = uart_rx_tb_en ? uart_rx_tb_drive : uart_tx;

    axil_uart #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(12),
        .STRB_WIDTH(STRB_WIDTH),
        .DEFAULT_BAUD_DIV(16'd10)
    ) u_uart (
        .clk(clk),
        .rst(~rstn),

        .uart_tx(uart_tx),
        .uart_rx(uart_rx),

        .s_axil_awaddr(m_axil_awaddr[1*ADDR_WIDTH +: 12]),
        .s_axil_awprot(m_axil_awprot[1*3 +: 3]),
        .s_axil_awvalid(m_axil_awvalid[1]),
        .s_axil_awready(m_axil_awready[1]),
        .s_axil_wdata(m_axil_wdata[1*DATA_WIDTH +: DATA_WIDTH]),
        .s_axil_wstrb(m_axil_wstrb[1*STRB_WIDTH +: STRB_WIDTH]),
        .s_axil_wvalid(m_axil_wvalid[1]),
        .s_axil_wready(m_axil_wready[1]),
        .s_axil_bresp(m_axil_bresp[1*2 +: 2]),
        .s_axil_bvalid(m_axil_bvalid[1]),
        .s_axil_bready(m_axil_bready[1]),
        .s_axil_araddr(m_axil_araddr[1*ADDR_WIDTH +: 12]),
        .s_axil_arprot(m_axil_arprot[1*3 +: 3]),
        .s_axil_arvalid(m_axil_arvalid[1]),
        .s_axil_arready(m_axil_arready[1]),
        .s_axil_rdata(m_axil_rdata[1*DATA_WIDTH +: DATA_WIDTH]),
        .s_axil_rresp(m_axil_rresp[1*2 +: 2]),
        .s_axil_rvalid(m_axil_rvalid[1]),
        .s_axil_rready(m_axil_rready[1])
    );

    axil_gpio #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(12),
        .STRB_WIDTH(STRB_WIDTH),
        .N_GPIO(N_GPIO)
    ) u_gpio (
        .clk(clk),
        .rst(~rstn),

        .s_axil_awaddr(m_axil_awaddr[2*ADDR_WIDTH +: 12]),
        .s_axil_awprot(m_axil_awprot[2*3 +: 3]),
        .s_axil_awvalid(m_axil_awvalid[2]),
        .s_axil_awready(m_axil_awready[2]),
        .s_axil_wdata(m_axil_wdata[2*DATA_WIDTH +: DATA_WIDTH]),
        .s_axil_wstrb(m_axil_wstrb[2*STRB_WIDTH +: STRB_WIDTH]),
        .s_axil_wvalid(m_axil_wvalid[2]),
        .s_axil_wready(m_axil_wready[2]),
        .s_axil_bresp(m_axil_bresp[2*2 +: 2]),
        .s_axil_bvalid(m_axil_bvalid[2]),
        .s_axil_bready(m_axil_bready[2]),
        .s_axil_araddr(m_axil_araddr[2*ADDR_WIDTH +: 12]),
        .s_axil_arprot(m_axil_arprot[2*3 +: 3]),
        .s_axil_arvalid(m_axil_arvalid[2]),
        .s_axil_arready(m_axil_arready[2]),
        .s_axil_rdata(m_axil_rdata[2*DATA_WIDTH +: DATA_WIDTH]),
        .s_axil_rresp(m_axil_rresp[2*2 +: 2]),
        .s_axil_rvalid(m_axil_rvalid[2]),
        .s_axil_rready(m_axil_rready[2]),
        .gpio(gpio_wiring)
    );

    axil_timer #(
        .DATA_WIDTH(DATA_WIDTH),
        .ADDR_WIDTH(12),
        .STRB_WIDTH(STRB_WIDTH)
    ) u_timer (
        .clk(clk),
        .rstn(rstn),

        .s_axil_awaddr(m_axil_awaddr[3*ADDR_WIDTH +: 12]),
        .s_axil_awprot(m_axil_awprot[3*3 +: 3]),
        .s_axil_awvalid(m_axil_awvalid[3]),
        .s_axil_awready(m_axil_awready[3]),
        .s_axil_wdata(m_axil_wdata[3*DATA_WIDTH +: DATA_WIDTH]),
        .s_axil_wstrb(m_axil_wstrb[3*STRB_WIDTH +: STRB_WIDTH]),
        .s_axil_wvalid(m_axil_wvalid[3]),
        .s_axil_wready(m_axil_wready[3]),
        .s_axil_bresp(m_axil_bresp[3*2 +: 2]),
        .s_axil_bvalid(m_axil_bvalid[3]),
        .s_axil_bready(m_axil_bready[3]),
        .s_axil_araddr(m_axil_araddr[3*ADDR_WIDTH +: 12]),
        .s_axil_arprot(m_axil_arprot[3*3 +: 3]),
        .s_axil_arvalid(m_axil_arvalid[3]),
        .s_axil_arready(m_axil_arready[3]),
        .s_axil_rdata(m_axil_rdata[3*DATA_WIDTH +: DATA_WIDTH]),
        .s_axil_rresp(m_axil_rresp[3*2 +: 2]),
        .s_axil_rvalid(m_axil_rvalid[3]),
        .s_axil_rready(m_axil_rready[3]),
        .ext_event_i(timer_ext_event),
        .timer_irq_o(timer_irq_wire)
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (rstn) begin
            cycle_counter <= cycle_counter + 1;
            if (uut.mem_wb_valid) begin
                instr_counter <= instr_counter + 1;
            end
        end
    end

    always @(posedge clk) begin
        if (!rstn || wb_mon_clear) begin
            drain_fire_count <= 0;
            drain_during_flush_count <= 0;
            drain_during_div_count <= 0;
            drain_during_full_count <= 0;
            drain_during_pred_count <= 0;
            wb_axi_complete_count <= 0;
            wb_max_occupancy <= 0;
            fence_stall_cycles <= 0;
            fence_marker_wb_count <= -1;
            fence_marker_seen <= 1'b0;
            amo_store_miss_count <= 0;
        end else begin
            if (uut.ex_mem_valid && uut.ex_mem_is_amo && uut.ex_mem_is_store &&
                uut.data_cache_cs && !uut.data_cache_cache_hit)
                amo_store_miss_count <= amo_store_miss_count + 1;
            if (uut.fence_stall)
                fence_stall_cycles <= fence_stall_cycles + 1;
            if (uut.id_ex_valid && uut.id_ex_ir == FENCE_MARKER_IR && !fence_marker_seen) begin
                fence_marker_seen <= 1'b1;
                fence_marker_wb_count <= uut.write_buffer_inst.elem_count;
            end
            if (uut.write_buffer_inst.elem_count > wb_max_occupancy)
                wb_max_occupancy <= uut.write_buffer_inst.elem_count;
            if (uut.drain_wb) begin
                drain_fire_count <= drain_fire_count + 1;
                if (uut.prediction_flush)
                    drain_during_flush_count <= drain_during_flush_count + 1;
                if (uut.div_stall)
                    drain_during_div_count <= drain_during_div_count + 1;
                if (uut.full_out)
                    drain_during_full_count <= drain_during_full_count + 1;
                if (uut.drain_prediction && !uut.div_stall && !uut.full_out)
                    drain_during_pred_count <= drain_during_pred_count + 1;
            end
            if (uut.mem_op_is_write_buffer_r && uut.mem_op_pending && uut.mem_ready)
                wb_axi_complete_count <= wb_axi_complete_count + 1;
        end
    end

    task check_reg;
        input [4:0] reg_num;
        input [31:0] expected;
        input [255:0] test_name;
        reg [31:0] actual;
        begin
            test_count = test_count + 1;
            case (reg_num)
                5'd1:  actual = uut.reg_file.reg_r1_q;
                5'd2:  actual = uut.reg_file.reg_r2_q;
                5'd3:  actual = uut.reg_file.reg_r3_q;
                5'd4:  actual = uut.reg_file.reg_r4_q;
                5'd5:  actual = uut.reg_file.reg_r5_q;
                5'd6:  actual = uut.reg_file.reg_r6_q;
                5'd7:  actual = uut.reg_file.reg_r7_q;
                5'd8:  actual = uut.reg_file.reg_r8_q;
                5'd9:  actual = uut.reg_file.reg_r9_q;
                5'd10: actual = uut.reg_file.reg_r10_q;
                5'd11: actual = uut.reg_file.reg_r11_q;
                5'd12: actual = uut.reg_file.reg_r12_q;
                5'd13: actual = uut.reg_file.reg_r13_q;
                5'd14: actual = uut.reg_file.reg_r14_q;
                5'd15: actual = uut.reg_file.reg_r15_q;
                5'd16: actual = uut.reg_file.reg_r16_q;
                5'd17: actual = uut.reg_file.reg_r17_q;
                5'd18: actual = uut.reg_file.reg_r18_q;
                5'd19: actual = uut.reg_file.reg_r19_q;
                5'd20: actual = uut.reg_file.reg_r20_q;
                5'd21: actual = uut.reg_file.reg_r21_q;
                5'd22: actual = uut.reg_file.reg_r22_q;
                5'd23: actual = uut.reg_file.reg_r23_q;
                5'd24: actual = uut.reg_file.reg_r24_q;
                5'd25: actual = uut.reg_file.reg_r25_q;
                5'd26: actual = uut.reg_file.reg_r26_q;
                5'd27: actual = uut.reg_file.reg_r27_q;
                5'd28: actual = uut.reg_file.reg_r28_q;
                5'd29: actual = uut.reg_file.reg_r29_q;
                5'd30: actual = uut.reg_file.reg_r30_q;
                5'd31: actual = uut.reg_file.reg_r31_q;
                default: actual = 32'hDEADBEEF;
            endcase

            if (actual == expected) begin
                pass_count = pass_count + 1;
                $display("  [PASS] %0s: x%0d = %0d (%0d signed)", test_name, reg_num, actual, $signed(actual));
            end else begin
                fail_count = fail_count + 1;
                $display("  [FAIL] %0s: x%0d = %0d (%0d signed), expected %0d (%0d signed)",
                         test_name, reg_num, actual, $signed(actual), expected, $signed(expected));
            end
        end
    endtask

    `include "dcache_probe.svh"

    task check_mem;
        input [31:0] addr;
        input [31:0] expected;
        input [255:0] test_name;
        reg [31:0] actual;
        reg        in_cache;
        reg        in_write_buffer;
        begin
            test_count = test_count + 1;
            actual = dc_lookup(addr);
            in_cache        = (dc_where == 1);
            in_write_buffer = (dc_where == 2);

            if (actual == expected) begin
                pass_count = pass_count + 1;
                if (in_write_buffer)
                    $display("  [PASS] %0s: write-buffer[0x%04h] = %0d [WARN: RAM writeback not verified]",
                             test_name, addr, actual);
                else
                    $display("  [PASS] %0s: %s[0x%04h] = %0d",
                             test_name, in_cache ? "cache" : "  mem", addr, actual);
            end else begin
                fail_count = fail_count + 1;
                if (in_write_buffer)
                    $display("  [FAIL] %0s: write-buffer[0x%04h] = %0d (expected %0d) [WARN: RAM writeback not verified]",
                             test_name, addr, actual, expected);
                else
                    $display("  [FAIL] %0s: %s[0x%04h] = %0d (expected %0d)",
                             test_name, in_cache ? "cache" : "  mem", addr, actual, expected);
            end
        end
    endtask

    task check_ram;
        input [31:0] addr;
        input [31:0] expected;
        input [255:0] test_name;
        reg [31:0] actual;
        begin
            test_count = test_count + 1;
            actual = u_axil_ram.mem[addr >> 2];
            if (actual == expected) begin
                pass_count = pass_count + 1;
                $display("  [PASS] %0s: ram[0x%04h] = %0d", test_name, addr, actual);
            end else begin
                fail_count = fail_count + 1;
                $display("  [FAIL] %0s: ram[0x%04h] = %0d (expected %0d)",
                         test_name, addr, actual, expected);
            end
        end
    endtask

    task reset_wb_monitors;
        begin
            wb_mon_clear = 1'b1;
            @(posedge clk);
            wb_mon_clear = 1'b0;
        end
    endtask

    task dump_wb_state;
        input [255:0] tag;
        integer k;
        integer idx;
        begin
            $display("  [WB-DUMP] %0s: count=%0d full=%0b empty=%0b hit_pred=%0d drain_pred=%0b div_stall=%0b drain_wb=%0b",
                     tag,
                     uut.write_buffer_inst.elem_count,
                     uut.full_out,
                     uut.empty_out,
                     uut.instruction_hit_pred,
                     uut.drain_prediction,
                     uut.div_stall,
                     uut.drain_wb);
            $display("  [WB-DUMP] drain_fire=%0d during_full=%0d during_div=%0d during_pred=%0d during_flush=%0d axi_wb_wr=%0d max_occ=%0d",
                     drain_fire_count,
                     drain_during_full_count,
                     drain_during_div_count,
                     drain_during_pred_count,
                     drain_during_flush_count,
                     wb_axi_complete_count,
                     wb_max_occupancy);
            for (k = 0; k < 8; k = k + 1) begin
                idx = (uut.write_buffer_inst.read_pointer + k) % 8;
                if (k < uut.write_buffer_inst.elem_count)
                    $display("    slot[%0d] addr=0x%08h line=%032h valid=%0b",
                             k,
                             uut.write_buffer_inst.write_buffer_address[idx],
                             uut.write_buffer_inst.write_buffer_data[idx],
                             uut.write_buffer_inst.write_buffer_valid[idx]);
            end
        end
    endtask

    task check_int;
        input integer actual;
        input integer expected;
        input [255:0] test_name;
        begin
            test_count = test_count + 1;
            if (actual == expected) begin
                pass_count = pass_count + 1;
                $display("  [PASS] %0s: %0d", test_name, actual);
            end else begin
                fail_count = fail_count + 1;
                $display("  [FAIL] %0s: %0d (expected %0d)", test_name, actual, expected);
            end
        end
    endtask

    task check_wb_count;
        input integer expected;
        input [255:0] test_name;
        begin
            check_int(uut.write_buffer_inst.elem_count, expected, test_name);
        end
    endtask

    task check_wb_count_at_most;
        input integer max_allowed;
        input [255:0] test_name;
        begin
            test_count = test_count + 1;
            if (uut.write_buffer_inst.elem_count <= max_allowed) begin
                pass_count = pass_count + 1;
                $display("  [PASS] %0s: count=%0d (<= %0d)",
                         test_name, uut.write_buffer_inst.elem_count, max_allowed);
            end else begin
                fail_count = fail_count + 1;
                $display("  [FAIL] %0s: count=%0d (expected <= %0d)",
                         test_name, uut.write_buffer_inst.elem_count, max_allowed);
            end
        end
    endtask

    task check_ram_range_conflict;
        input integer n_vals;
        input [255:0] test_name;
        integer i;
        begin
            for (i = 0; i < n_vals; i = i + 1)
                check_ram(32'h0100 + (i * 32'h400), i + 1, test_name);
        end
    endtask

    task check_mem_range_conflict;
        input integer n_vals;
        input [255:0] test_name;
        integer i;
        begin
            for (i = 0; i < n_vals; i = i + 1)
                check_mem(32'h0100 + (i * 32'h400), i + 1, test_name);
        end
    endtask

    function automatic [31:0] read_mem_or_cache;
        input [31:0] addr;
        begin
            read_mem_or_cache = dc_lookup(addr);
        end
    endfunction

    task wait_cycles;
        input integer n;
        begin
            repeat(n) @(posedge clk);
        end
    endtask

    task reset_cpu;
        begin
            total_cycles = total_cycles + cycle_counter;
            total_instrs = total_instrs + instr_counter;

            if (resets_done > 0) begin
                total_internal_cycles = total_internal_cycles + uut.u_csr_file.mcycle_r;
                total_internal_instrs = total_internal_instrs + uut.u_csr_file.minstret_r;
                total_internal_cache_hits = total_internal_cache_hits + uut.u_csr_file.mhpmcounter3_r;
                total_internal_dcache_hits = total_internal_dcache_hits + uut.u_csr_file.mhpmcounter4_r;
                total_internal_memory_writes = total_internal_memory_writes + uut.u_csr_file.mhpmcounter6_r;
                total_internal_memory_reads = total_internal_memory_reads + uut.u_csr_file.mhpmcounter5_r;
            end
            resets_done = resets_done + 1;

            cycle_counter = 0;
            instr_counter = 0;

            rstn = 0;
            wait_cycles(10);
            rstn = 1;
            wait_cycles(5);
        end
    endtask

    task verify_counters;
        input integer exp_writes;
        input integer exp_reads;
        input integer exp_dcache_hits;
        input [255:0] test_name;
        reg writes_ok, reads_ok, dcache_ok;
        begin
            total_memory_writes = total_memory_writes + exp_writes;
            total_memory_reads = total_memory_reads + exp_reads;

            writes_ok = (uut.u_csr_file.mhpmcounter6_r == exp_writes);
            reads_ok  = (uut.u_csr_file.mhpmcounter5_r == exp_reads);
            dcache_ok = (exp_dcache_hits < 0) || (uut.u_csr_file.mhpmcounter4_r == exp_dcache_hits);

            if (writes_ok && reads_ok && dcache_ok) begin
                if (exp_dcache_hits >= 0)
                    $display("  [PERF] %0s: Writes=%0d, Reads=%0d, D$Hits=%0d (MATCH)",
                             test_name, uut.u_csr_file.mhpmcounter6_r,
                             uut.u_csr_file.mhpmcounter5_r,
                             uut.u_csr_file.mhpmcounter4_r);
                else
                    $display("  [PERF] %0s: Writes=%0d, Reads=%0d (MATCH)",
                             test_name, uut.u_csr_file.mhpmcounter6_r,
                             uut.u_csr_file.mhpmcounter5_r);
            end else begin
                if (exp_dcache_hits >= 0)
                    $display("  [PERF-FAIL] %0s: Writes=%0d (Exp %0d), Reads=%0d (Exp %0d), D$Hits=%0d (Exp %0d)",
                             test_name, uut.u_csr_file.mhpmcounter6_r, exp_writes,
                             uut.u_csr_file.mhpmcounter5_r, exp_reads,
                             uut.u_csr_file.mhpmcounter4_r, exp_dcache_hits);
                else
                    $display("  [PERF-FAIL] %0s: Writes=%0d (Exp %0d), Reads=%0d (Exp %0d)",
                             test_name, uut.u_csr_file.mhpmcounter6_r, exp_writes,
                             uut.u_csr_file.mhpmcounter5_r, exp_reads);
                fail_count = fail_count + 1;
            end
        end
    endtask

    reg [4095:0] linux_hex;
    initial begin
        if (!$value$plusargs("linux_hex=%s", linux_hex)) linux_hex = "build/linux-entry-test.hex";
        rstn = 0;
        gpio_test_drive = 0;
        gpio_test_en = 0;
        #20;
        $readmemh(linux_hex, u_axil_ram.mem, 0, 4095);
        reset_cpu();
        #2000000;
        check_mem('h3000, 1, "M WFI legal");
        check_mem('h3004, 2, "FENCE.I sees modified instruction");
        check_mem('h3008, 3, "repeated FENCE.I updates cached code");
        check_mem('h300c, 3, "three U-mode syscalls returned");
        check_mem('h3010, 9, "nine privilege violations trap");
        check_mem('h3014, 1, "timer IRQ from U with MIE zero");
        check_mem('h3018, 0, "no unexpected exception");
        check_mem('h301c, 'h600d, "completed in userspace");
        check_mem('h3020, 0, "IRQ saved MPP=U and MIE=0");
        check_mem('h3028, 1, "enabled U counters accessible");
        check_mem('h302c, 1, "U reads nonzero data-cache miss low alias");
        check_mem('h3030, 0, "U reads data-cache miss high alias");
        check_int(uut.csr_privilege_m, 0, "returned to U-mode");
        check_int(u_axil_ram.mem['h1000/4], 'h00300513, "dirty code reached RAM");
        for (integer i=0; i<10; i=i+1)
            check_int(u_axil_ram.mem[('h4000+i*1024)/4], 10-i, "dirty data reached RAM");
        if (fail_count) $fatal(1, "Linux architecture checks failed: %0d", fail_count);
        $display("LINUX ARCHITECTURE CHECKS PASS (%0d)", pass_count);
        $finish;
    end
endmodule
