/*

Copyright (c) 2018 Alex Forencich

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.

*/

module axil_ram #
(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 32,
    parameter STRB_WIDTH = (DATA_WIDTH/8),
    parameter PIPELINE_OUTPUT = 0,
    parameter INIT_FILE_0 = "",
    parameter INIT_FILE_1 = "",
    parameter INIT_FILE_2 = "",
    parameter INIT_FILE_3 = ""
)
(
    input  wire                   clk,
    input  wire                   rstn,

    input  wire [ADDR_WIDTH-1:0]  s_axil_awaddr,
    input  wire [2:0]             s_axil_awprot,
    input  wire [7:0]             s_axil_awlen,
    input  wire                   s_axil_awvalid,

    output wire                   s_axil_awready,
    input  wire [DATA_WIDTH-1:0]  s_axil_wdata,
    input  wire [STRB_WIDTH-1:0]  s_axil_wstrb,
    input  wire                   s_axil_wlast,
    input  wire                   s_axil_wvalid,
    output wire                   s_axil_wready,
    output wire [1:0]             s_axil_bresp,
    output wire                   s_axil_bvalid,
    input  wire                   s_axil_bready,
    input  wire [ADDR_WIDTH-1:0]  s_axil_araddr,
    input  wire [2:0]             s_axil_arprot,
    input  wire [7:0]             s_axil_arlen,
    input  wire                   s_axil_arvalid,
    output wire                   s_axil_arready,
    output wire [DATA_WIDTH-1:0]  s_axil_rdata,
    output wire [1:0]             s_axil_rresp,
    output wire                   s_axil_rlast,
    output wire                   s_axil_rvalid,
    input  wire                   s_axil_rready
);

localparam VALID_ADDR_WIDTH = ADDR_WIDTH - $clog2(STRB_WIDTH);

reg mem_wr_en;
reg mem_rd_en;

reg s_axil_awready_reg = 1'b0, s_axil_awready_next;
reg s_axil_wready_reg = 1'b0, s_axil_wready_next;
reg s_axil_bvalid_reg = 1'b0, s_axil_bvalid_next;
reg s_axil_arready_reg = 1'b0, s_axil_arready_next;
reg [DATA_WIDTH-1:0] s_axil_rdata_reg = {DATA_WIDTH{1'b0}};
reg s_axil_rvalid_reg = 1'b0, s_axil_rvalid_next;
reg [DATA_WIDTH-1:0] s_axil_rdata_pipe_reg = {DATA_WIDTH{1'b0}};
reg s_axil_rvalid_pipe_reg = 1'b0;

reg [7:0] rd_left = 8'd0;
reg [ADDR_WIDTH-$clog2(STRB_WIDTH)-1:0] rd_idx = 0, rd_cur = 0;
reg s_axil_rlast_reg = 1'b1, s_axil_rlast_pipe_reg = 1'b1;
reg wr_burst_active = 1'b0, wr_burst_awready = 1'b0, wr_burst_wready = 1'b0;
reg [7:0] wr_left = 8'd0;
reg [ADDR_WIDTH-$clog2(STRB_WIDTH)-1:0] wr_idx = 0;

wire [VALID_ADDR_WIDTH-1:0] s_axil_awaddr_valid = s_axil_awaddr >> (ADDR_WIDTH - VALID_ADDR_WIDTH);
wire [VALID_ADDR_WIDTH-1:0] s_axil_araddr_valid = s_axil_araddr >> (ADDR_WIDTH - VALID_ADDR_WIDTH);
wire burst_w_hs = wr_burst_active && wr_burst_wready && s_axil_wvalid;
wire [VALID_ADDR_WIDTH-1:0] wr_addr = burst_w_hs ? wr_idx : s_axil_awaddr_valid;
wire [VALID_ADDR_WIDTH-1:0] rd_addr = mem_rd_en ? ((rd_left != 8'd0) ? rd_idx : s_axil_araddr_valid) : rd_cur;

(* ramstyle = "M9K", ram_init_file = INIT_FILE_0 *) reg [7:0] mem0 [(2**VALID_ADDR_WIDTH)-1:0];
(* ramstyle = "M9K", ram_init_file = INIT_FILE_1 *) reg [7:0] mem1 [(2**VALID_ADDR_WIDTH)-1:0];
(* ramstyle = "M9K", ram_init_file = INIT_FILE_2 *) reg [7:0] mem2 [(2**VALID_ADDR_WIDTH)-1:0];
(* ramstyle = "M9K", ram_init_file = INIT_FILE_3 *) reg [7:0] mem3 [(2**VALID_ADDR_WIDTH)-1:0];

assign s_axil_awready = s_axil_awready_reg | wr_burst_awready;
assign s_axil_wready = s_axil_wready_reg | wr_burst_wready;
assign s_axil_bresp = 2'b00;
assign s_axil_bvalid = s_axil_bvalid_reg;
assign s_axil_arready = s_axil_arready_reg;
assign s_axil_rresp = 2'b00;

assign s_axil_rdata = PIPELINE_OUTPUT ? s_axil_rdata_pipe_reg : s_axil_rdata_reg;
assign s_axil_rvalid = PIPELINE_OUTPUT ? s_axil_rvalid_pipe_reg : s_axil_rvalid_reg;
assign s_axil_rlast  = PIPELINE_OUTPUT ? s_axil_rlast_pipe_reg : s_axil_rlast_reg;

always @* begin
    mem_wr_en = 1'b0;

    s_axil_awready_next = 1'b0;
    s_axil_wready_next = 1'b0;
    s_axil_bvalid_next = s_axil_bvalid_reg && !s_axil_bready;

    if (s_axil_awvalid && s_axil_awlen == 8'd0 && !wr_burst_active && !wr_burst_awready &&
        s_axil_wvalid && (!s_axil_bvalid || s_axil_bready) && (!s_axil_awready && !s_axil_wready)) begin
        s_axil_awready_next = 1'b1;
        s_axil_wready_next = 1'b1;
        s_axil_bvalid_next = 1'b1;

        mem_wr_en = 1'b1;
    end
end

always @(posedge clk) begin
    if ((mem_wr_en || burst_w_hs) && s_axil_wstrb[0])
        mem0[wr_addr] <= s_axil_wdata[7:0];
    s_axil_rdata_reg[7:0] <= mem0[rd_addr];
end

always @(posedge clk) begin
    if ((mem_wr_en || burst_w_hs) && s_axil_wstrb[1])
        mem1[wr_addr] <= s_axil_wdata[15:8];
    s_axil_rdata_reg[15:8] <= mem1[rd_addr];
end

always @(posedge clk) begin
    if ((mem_wr_en || burst_w_hs) && s_axil_wstrb[2])
        mem2[wr_addr] <= s_axil_wdata[23:16];
    s_axil_rdata_reg[23:16] <= mem2[rd_addr];
end

always @(posedge clk) begin
    if ((mem_wr_en || burst_w_hs) && s_axil_wstrb[3])
        mem3[wr_addr] <= s_axil_wdata[31:24];
    s_axil_rdata_reg[31:24] <= mem3[rd_addr];
end

always @(posedge clk) begin
    s_axil_awready_reg <= s_axil_awready_next;
    s_axil_wready_reg <= s_axil_wready_next;
    s_axil_bvalid_reg <= s_axil_bvalid_next;

    wr_burst_awready <= 1'b0;
    if (!wr_burst_active) begin
        if (wr_burst_awready && s_axil_awvalid) begin
            wr_burst_active <= 1'b1;
            wr_burst_wready <= 1'b1;
            wr_idx  <= s_axil_awaddr_valid;
            wr_left <= s_axil_awlen;
        end else if (s_axil_awvalid && s_axil_awlen != 8'd0 && !s_axil_awready_reg &&
                     !s_axil_bvalid && !wr_burst_awready) begin
            wr_burst_awready <= 1'b1;
        end
    end else if (burst_w_hs) begin
        wr_idx <= wr_idx + 1'b1;
        if (wr_left == 8'd0) begin
            wr_burst_active <= 1'b0;
            wr_burst_wready <= 1'b0;
            s_axil_bvalid_reg <= 1'b1;
        end else begin
            wr_left <= wr_left - 8'd1;
        end
    end

    if (~rstn) begin
        s_axil_awready_reg <= 1'b0;
        s_axil_wready_reg <= 1'b0;
        s_axil_bvalid_reg <= 1'b0;
        wr_burst_active <= 1'b0;
        wr_burst_awready <= 1'b0;
        wr_burst_wready <= 1'b0;
    end
end

always @* begin
    mem_rd_en = 1'b0;

    s_axil_arready_next = 1'b0;
    s_axil_rvalid_next = s_axil_rvalid_reg && !(s_axil_rready || (PIPELINE_OUTPUT && !s_axil_rvalid_pipe_reg));

    if (rd_left != 8'd0) begin
        if (!s_axil_rvalid || s_axil_rready || (PIPELINE_OUTPUT && !s_axil_rvalid_pipe_reg)) begin
            s_axil_rvalid_next = 1'b1;
            mem_rd_en = 1'b1;
        end
    end else if (s_axil_arvalid && (!s_axil_rvalid || s_axil_rready || (PIPELINE_OUTPUT && !s_axil_rvalid_pipe_reg)) && (!s_axil_arready)) begin
        s_axil_arready_next = 1'b1;
        s_axil_rvalid_next = 1'b1;

        mem_rd_en = 1'b1;
    end
end

always @(posedge clk) begin
    s_axil_arready_reg <= s_axil_arready_next;
    s_axil_rvalid_reg <= s_axil_rvalid_next;

    if (mem_rd_en) begin
        rd_cur <= rd_addr;
        if (rd_left != 8'd0) begin
            s_axil_rlast_reg <= (rd_left == 8'd1);
            rd_idx  <= rd_idx + 1'b1;
            rd_left <= rd_left - 8'd1;
        end else begin
            s_axil_rlast_reg <= (s_axil_arlen == 8'd0);
            rd_idx  <= s_axil_araddr_valid + 1'b1;
            rd_left <= s_axil_arlen;
        end
    end

    if (!s_axil_rvalid_pipe_reg || s_axil_rready) begin
        s_axil_rdata_pipe_reg <= s_axil_rdata_reg;
        s_axil_rvalid_pipe_reg <= s_axil_rvalid_reg;
        s_axil_rlast_pipe_reg <= s_axil_rlast_reg;
    end

    if (~rstn) begin
        s_axil_arready_reg <= 1'b0;
        s_axil_rvalid_reg <= 1'b0;
        s_axil_rvalid_pipe_reg <= 1'b0;
        rd_left <= 8'd0;
    end
end

endmodule
