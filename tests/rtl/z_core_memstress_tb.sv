/*

Copyright (c) 2026 Pau Díaz Cuesta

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

`timescale 1ns/1ps

module memstress_slice #(parameter W = 32) (
    input  wire         clk, rstn,
    input  wire         go,
    input  wire         in_valid,
    output wire         in_ready,
    input  wire [W-1:0] in_data,
    output wire         out_valid,
    input  wire         out_ready,
    output reg  [W-1:0] out_data
);
    reg full, shown;
    assign in_ready  = !full;
    assign out_valid = full && shown;
    always @(posedge clk) begin
        if (!rstn) begin
            full <= 1'b0; shown <= 1'b0;
        end else begin
            if (out_valid && out_ready) begin
                full <= 1'b0; shown <= 1'b0;
            end else if (full && !shown && go) begin
                shown <= 1'b1;
            end
            if (in_valid && in_ready) begin
                full <= 1'b1; shown <= go; out_data <= in_data;
            end
        end
    end
endmodule

module z_core_memstress_tb;
    localparam DATA_WIDTH = 32, ADDR_WIDTH = 32, STRB_WIDTH = 4;
    localparam S_COUNT = 1, M_COUNT = 2, M_REGIONS = 1;
    localparam [M_COUNT*ADDR_WIDTH-1:0] M_BASE_ADDR = {32'h0400_0000, 32'h0000_0000};
    localparam [M_COUNT*32-1:0] M_ADDR_WIDTH_CONF = {32'd12, 32'd26};

    reg clk = 0, rstn = 0;
    always #5 clk = ~clk;

    wire [2:0]  c_awid, c_bid, c_arid, c_rid;
    wire [31:0] c_awaddr, c_wdata, c_araddr, c_rdata;
    wire [2:0]  c_awprot, c_arprot;
    wire [7:0]  c_awlen, c_arlen;
    wire [3:0]  c_wstrb;
    wire [1:0]  c_bresp, c_rresp;
    wire        c_awvalid, c_awready, c_wlast, c_wvalid, c_wready, c_bvalid, c_bready;
    wire        c_arvalid, c_arready, c_rlast, c_rvalid, c_rready;

    wire [M_COUNT*32-1:0] m_awaddr, m_wdata, m_araddr, m_rdata;
    wire [M_COUNT*3-1:0]  m_awprot, m_arprot;
    wire [M_COUNT*8-1:0]  m_awlen, m_arlen;
    wire [M_COUNT*4-1:0]  m_wstrb;
    wire [M_COUNT*2-1:0]  m_bresp, m_rresp;
    wire [M_COUNT-1:0]    m_awvalid, m_awready, m_wvalid, m_wready, m_bvalid, m_bready;
    wire [M_COUNT-1:0]    m_arvalid, m_arready, m_rvalid, m_rready;

    z_core_control_u #(
        .INST_CACHE_DEPTH(256), .DATA_CACHE_DEPTH(256),
`ifdef NO_MSHR
        .MSHR_EN(0),
`endif
`ifdef NO_IPREFETCH
        .IPREFETCH_EN(0),
`endif
        .DATA_WIDTH(32)
    ) uut (
        .clk(clk), .rstn(rstn),
        .m_axil_awid(c_awid), .m_axil_awaddr(c_awaddr), .m_axil_awprot(c_awprot), .m_axil_awlen(c_awlen),
        .m_axil_awvalid(c_awvalid), .m_axil_awready(c_awready),
        .m_axil_wdata(c_wdata), .m_axil_wstrb(c_wstrb), .m_axil_wlast(c_wlast),
        .m_axil_wvalid(c_wvalid), .m_axil_wready(c_wready),
        .m_axil_bid(c_bid), .m_axil_bresp(c_bresp), .m_axil_bvalid(c_bvalid), .m_axil_bready(c_bready),
        .m_axil_arid(c_arid), .m_axil_araddr(c_araddr), .m_axil_arprot(c_arprot), .m_axil_arlen(c_arlen),
        .m_axil_arvalid(c_arvalid), .m_axil_arready(c_arready),
        .m_axil_rid(c_rid), .m_axil_rdata(c_rdata), .m_axil_rresp(c_rresp), .m_axil_rlast(c_rlast),
        .m_axil_rvalid(c_rvalid), .m_axil_rready(c_rready),
        .meip(1'b0), .mtip(1'b0), .msip(1'b0), .perf_sd_full(1'b0), .perf_sd_lcd(1'b0)
    );

    axil_interconnect #(
        .S_COUNT(S_COUNT), .M_COUNT(M_COUNT), .DATA_WIDTH(32), .ADDR_WIDTH(32), .STRB_WIDTH(4),
        .M_REGIONS(M_REGIONS), .M_BASE_ADDR(M_BASE_ADDR), .M_ADDR_WIDTH(M_ADDR_WIDTH_CONF)
    ) u_ic (
        .clk(clk), .rst(~rstn),
        .s_axil_awid(c_awid), .s_axil_awaddr(c_awaddr), .s_axil_awprot(c_awprot), .s_axil_awlen(c_awlen),
        .s_axil_awvalid(c_awvalid), .s_axil_awready(c_awready),
        .s_axil_wdata(c_wdata), .s_axil_wstrb(c_wstrb), .s_axil_wvalid(c_wvalid), .s_axil_wready(c_wready),
        .s_axil_bid(c_bid), .s_axil_bresp(c_bresp), .s_axil_bvalid(c_bvalid), .s_axil_bready(c_bready),
        .s_axil_arid(c_arid), .s_axil_araddr(c_araddr), .s_axil_arprot(c_arprot), .s_axil_arlen(c_arlen),
        .s_axil_arvalid(c_arvalid), .s_axil_arready(c_arready),
        .s_axil_rid(c_rid), .s_axil_rdata(c_rdata), .s_axil_rresp(c_rresp), .s_axil_rvalid(c_rvalid),
        .s_axil_rready(c_rready),
        .m_axil_awaddr(m_awaddr), .m_axil_awprot(m_awprot), .m_axil_awlen(m_awlen),
        .m_axil_awvalid(m_awvalid), .m_axil_awready(m_awready),
        .m_axil_wdata(m_wdata), .m_axil_wstrb(m_wstrb), .m_axil_wvalid(m_wvalid), .m_axil_wready(m_wready),
        .m_axil_bresp(m_bresp), .m_axil_bvalid(m_bvalid), .m_axil_bready(m_bready),
        .m_axil_araddr(m_araddr), .m_axil_arprot(m_arprot), .m_axil_arlen(m_arlen),
        .m_axil_arvalid(m_arvalid), .m_axil_arready(m_arready),
        .m_axil_rdata(m_rdata), .m_axil_rresp(m_rresp), .m_axil_rvalid(m_rvalid), .m_axil_rready(m_rready)
    );
    assign c_rlast = 1'b0;

    integer throttle;
    reg [31:0] lfsr;
    always @(posedge clk)
        lfsr <= {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
    wire tgo = (throttle == 0);
    wire g_ar = tgo || lfsr[3], g_aw = tgo || lfsr[9], g_w = tgo || (lfsr[14] | lfsr[15]);
    wire g_r = tgo || (lfsr[20] | lfsr[27]), g_b = tgo || lfsr[30];

    wire        r_arvalid, r_arready, r_awvalid, r_awready, r_wvalid, r_wready;
    wire        r_rvalid, r_rready, r_bvalid, r_bready;
    wire [39:0] r_ar, r_aw;
    wire [35:0] r_w;
    wire [33:0] r_r;
    wire [1:0]  r_b;
    wire [31:0] ram_rdata;
    wire [1:0]  ram_rresp, ram_bresp;
    wire        ram_rvalid, ram_rready, ram_bvalid, ram_bready;

    memstress_slice #(40) s_ar (.clk(clk), .rstn(rstn), .go(g_ar),
        .in_valid(m_arvalid[0]), .in_ready(m_arready[0]), .in_data({m_arlen[7:0], m_araddr[31:0]}),
        .out_valid(r_arvalid), .out_ready(r_arready), .out_data(r_ar));
    memstress_slice #(40) s_aw (.clk(clk), .rstn(rstn), .go(g_aw),
        .in_valid(m_awvalid[0]), .in_ready(m_awready[0]), .in_data({m_awlen[7:0], m_awaddr[31:0]}),
        .out_valid(r_awvalid), .out_ready(r_awready), .out_data(r_aw));
    memstress_slice #(36) s_w (.clk(clk), .rstn(rstn), .go(g_w),
        .in_valid(m_wvalid[0]), .in_ready(m_wready[0]), .in_data({m_wstrb[3:0], m_wdata[31:0]}),
        .out_valid(r_wvalid), .out_ready(r_wready), .out_data(r_w));
    memstress_slice #(34) s_r (.clk(clk), .rstn(rstn), .go(g_r),
        .in_valid(ram_rvalid), .in_ready(ram_rready), .in_data({ram_rresp, ram_rdata}),
        .out_valid(m_rvalid[0]), .out_ready(m_rready[0]), .out_data(r_r));
    memstress_slice #(2) s_b (.clk(clk), .rstn(rstn), .go(g_b),
        .in_valid(ram_bvalid), .in_ready(ram_bready), .in_data(ram_bresp),
        .out_valid(m_bvalid[0]), .out_ready(m_bready[0]), .out_data(r_b));
    assign m_rdata[31:0] = r_r[31:0];
    assign m_rresp[1:0]  = r_r[33:32];
    assign m_bresp[1:0]  = r_b;

    axil_ram #(.DATA_WIDTH(32), .ADDR_WIDTH(16), .STRB_WIDTH(4), .PIPELINE_OUTPUT(0)) u_ram (
        .clk(clk), .rstn(rstn),
        .s_axil_awid(3'd0), .s_axil_awaddr(r_aw[15:0]), .s_axil_awprot(3'd0), .s_axil_awlen(r_aw[39:32]),
        .s_axil_awvalid(r_awvalid), .s_axil_awready(r_awready),
        .s_axil_wdata(r_w[31:0]), .s_axil_wstrb(r_w[35:32]), .s_axil_wlast(1'b0),
        .s_axil_wvalid(r_wvalid), .s_axil_wready(r_wready),
        .s_axil_bid(), .s_axil_bresp(ram_bresp), .s_axil_bvalid(ram_bvalid), .s_axil_bready(ram_bready),
        .s_axil_arid(3'd0), .s_axil_araddr(r_ar[15:0]), .s_axil_arprot(3'd0), .s_axil_arlen(r_ar[39:32]),
        .s_axil_arvalid(r_arvalid), .s_axil_arready(r_arready),
        .s_axil_rid(), .s_axil_rdata(ram_rdata), .s_axil_rresp(ram_rresp), .s_axil_rlast(),
        .s_axil_rvalid(ram_rvalid), .s_axil_rready(ram_rready)
    );

    reg        k_aw, k_w, k_b, k_r;
    reg [11:0] k_addr;
    reg [31:0] k_data;
    assign m_awready[1] = !k_aw && !k_b;
    assign m_wready[1]  = !k_w && !k_b;
    assign m_bvalid[1]  = k_b;
    assign m_bresp[3:2] = 2'b00;
    assign m_arready[1] = !k_r;
    assign m_rvalid[1]  = k_r;
    assign m_rdata[63:32] = 32'b0;
    assign m_rresp[3:2] = 2'b00;
    reg [31:0] res_a, res_b;
    reg        res_done;
    always @(posedge clk) begin
        if (!rstn) begin
            k_aw <= 0; k_w <= 0; k_b <= 0; k_r <= 0; res_done <= 0;
        end else begin
            if (m_awvalid[1] && m_awready[1]) begin k_aw <= 1; k_addr <= m_awaddr[43:32]; end
            if (m_wvalid[1] && m_wready[1]) begin k_w <= 1; k_data <= m_wdata[63:32]; end
            if (k_aw && k_w && !k_b) begin
                k_aw <= 0; k_w <= 0; k_b <= 1;
                case (k_addr)
                    12'h000: res_a <= k_data;
                    12'h004: res_b <= k_data;
                    12'h008: res_done <= (k_data == 32'h600D);
                    default: ;
                endcase
            end
            if (k_b && m_bready[1]) k_b <= 0;
            if (m_arvalid[1] && m_arready[1]) k_r <= 1;
            else if (k_r && m_rready[1]) k_r <= 0;
        end
    end

    reg [1023:0] hex;
    integer cycles, limit;
    initial begin
        if (!$value$plusargs("hex=%s", hex)) begin
            $display("MEMSTRESS ERROR no +hex"); $finish;
        end
        if (!$value$plusargs("throttle=%d", throttle)) throttle = 0;
        if (!$value$plusargs("limit=%d", limit)) limit = 3000000;
        lfsr = 32'h1234_5678 ^ (throttle * 32'h9E37_79B9);
        if (lfsr == 0) lfsr = 1;
        $readmemh(hex, u_ram.mem);
        rstn = 0;
        repeat (10) @(posedge clk);
        rstn = 1;
        cycles = 0;
        while (!res_done && cycles < limit) begin
            @(posedge clk);
            cycles = cycles + 1;
        end
        if (res_done)
            $display("MEMSTRESS RESULT a=%08h b=%08h cycles=%0d", res_a, res_b, cycles);
        else
            $display("MEMSTRESS TIMEOUT after %0d cycles (pc=%08h)", cycles, uut.PC);
        $finish;
    end
endmodule
