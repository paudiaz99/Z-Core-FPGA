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

module axil_interconnect #
(
    parameter S_COUNT = 4,
    parameter M_COUNT = 4,
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 32,
    parameter STRB_WIDTH = (DATA_WIDTH/8),
    parameter M_REGIONS = 1,
    parameter M_BASE_ADDR = 0,
    parameter M_ADDR_WIDTH = {M_COUNT{{M_REGIONS{32'd24}}}},
    parameter M_CONNECT_READ = {M_COUNT{{S_COUNT{1'b1}}}},
    parameter M_CONNECT_WRITE = {M_COUNT{{S_COUNT{1'b1}}}},
    parameter M_SECURE = {M_COUNT{1'b0}},
    parameter ID_WIDTH = 3
)
(
    input  wire                           clk,
    input  wire                           rst,

    input  wire [S_COUNT*ID_WIDTH-1:0]    s_axil_awid,
    input  wire [S_COUNT*ADDR_WIDTH-1:0]  s_axil_awaddr,
    input  wire [S_COUNT*3-1:0]           s_axil_awprot,
    input  wire [S_COUNT*8-1:0]           s_axil_awlen,
    input  wire [S_COUNT-1:0]             s_axil_awvalid,
    output wire [S_COUNT-1:0]             s_axil_awready,
    input  wire [S_COUNT*DATA_WIDTH-1:0]  s_axil_wdata,
    input  wire [S_COUNT*STRB_WIDTH-1:0]  s_axil_wstrb,
    input  wire [S_COUNT-1:0]             s_axil_wlast,
    input  wire [S_COUNT-1:0]             s_axil_wvalid,
    output wire [S_COUNT-1:0]             s_axil_wready,
    output wire [S_COUNT*ID_WIDTH-1:0]    s_axil_bid,
    output wire [S_COUNT*2-1:0]           s_axil_bresp,
    output wire [S_COUNT-1:0]             s_axil_bvalid,
    input  wire [S_COUNT-1:0]             s_axil_bready,
    input  wire [S_COUNT*ID_WIDTH-1:0]    s_axil_arid,
    input  wire [S_COUNT*ADDR_WIDTH-1:0]  s_axil_araddr,
    input  wire [S_COUNT*3-1:0]           s_axil_arprot,
    input  wire [S_COUNT*8-1:0]           s_axil_arlen,
    input  wire [S_COUNT-1:0]             s_axil_arvalid,
    output wire [S_COUNT-1:0]             s_axil_arready,
    output wire [S_COUNT*ID_WIDTH-1:0]    s_axil_rid,
    output wire [S_COUNT*DATA_WIDTH-1:0]  s_axil_rdata,
    output wire [S_COUNT*2-1:0]           s_axil_rresp,
    output wire [S_COUNT-1:0]             s_axil_rlast,
    output wire [S_COUNT-1:0]             s_axil_rvalid,
    input  wire [S_COUNT-1:0]             s_axil_rready,

    output wire [M_COUNT*ADDR_WIDTH-1:0]  m_axil_awaddr,
    output wire [M_COUNT*3-1:0]           m_axil_awprot,
    output wire [M_COUNT*8-1:0]           m_axil_awlen,
    output wire [M_COUNT-1:0]             m_axil_awvalid,
    input  wire [M_COUNT-1:0]             m_axil_awready,
    output wire [M_COUNT*DATA_WIDTH-1:0]  m_axil_wdata,
    output wire [M_COUNT*STRB_WIDTH-1:0]  m_axil_wstrb,
    output wire [M_COUNT-1:0]             m_axil_wlast,
    output wire [M_COUNT-1:0]             m_axil_wvalid,
    input  wire [M_COUNT-1:0]             m_axil_wready,
    input  wire [M_COUNT*2-1:0]           m_axil_bresp,
    input  wire [M_COUNT-1:0]             m_axil_bvalid,
    output wire [M_COUNT-1:0]             m_axil_bready,
    output wire [M_COUNT*ADDR_WIDTH-1:0]  m_axil_araddr,
    output wire [M_COUNT*3-1:0]           m_axil_arprot,
    output wire [M_COUNT*8-1:0]           m_axil_arlen,
    output wire [M_COUNT-1:0]             m_axil_arvalid,
    input  wire [M_COUNT-1:0]             m_axil_arready,
    input  wire [M_COUNT*DATA_WIDTH-1:0]  m_axil_rdata,
    input  wire [M_COUNT*2-1:0]           m_axil_rresp,
    input  wire [M_COUNT-1:0]             m_axil_rvalid,
    output wire [M_COUNT-1:0]             m_axil_rready
);

parameter CL_S_COUNT = $clog2(S_COUNT);
parameter CL_M_COUNT = $clog2(M_COUNT);

function [M_COUNT*M_REGIONS*ADDR_WIDTH-1:0] calcBaseAddrs(input [31:0] dummy);
    integer i;
    reg [ADDR_WIDTH-1:0] base;
    reg [ADDR_WIDTH-1:0] width;
    reg [ADDR_WIDTH-1:0] size;
    reg [ADDR_WIDTH-1:0] mask;
    begin
        calcBaseAddrs = {M_COUNT*M_REGIONS*ADDR_WIDTH{1'b0}};
        base = 0;
        for (i = 0; i < M_COUNT*M_REGIONS; i = i + 1) begin
            width = M_ADDR_WIDTH[i*32 +: 32];
            mask = {ADDR_WIDTH{1'b1}} >> (ADDR_WIDTH - width);
            size = mask + 1;
            if (width > 0) begin
                if ((base & mask) != 0) begin
                   base = base + size - (base & mask);
                end
                calcBaseAddrs[i * ADDR_WIDTH +: ADDR_WIDTH] = base;
                base = base + size;
            end
        end
    end
endfunction

parameter M_BASE_ADDR_INT = M_BASE_ADDR ? M_BASE_ADDR : calcBaseAddrs(0);

integer i, j;

initial begin
    for (i = 0; i < M_COUNT*M_REGIONS; i = i + 1) begin
        if (M_ADDR_WIDTH[i*32 +: 32] && (M_ADDR_WIDTH[i*32 +: 32] < $clog2(STRB_WIDTH) || M_ADDR_WIDTH[i*32 +: 32] > ADDR_WIDTH)) begin
            $error("Error: address width out of range (instance %m)");
            $finish;
        end
    end

    $display("Addressing configuration for axil_interconnect instance %m");
    for (i = 0; i < M_COUNT*M_REGIONS; i = i + 1) begin
        if (M_ADDR_WIDTH[i*32 +: 32]) begin
            $display("%2d (%2d): %x / %02d -- %x-%x",
                i/M_REGIONS, i%M_REGIONS,
                M_BASE_ADDR_INT[i*ADDR_WIDTH +: ADDR_WIDTH],
                M_ADDR_WIDTH[i*32 +: 32],
                M_BASE_ADDR_INT[i*ADDR_WIDTH +: ADDR_WIDTH] & ({ADDR_WIDTH{1'b1}} << M_ADDR_WIDTH[i*32 +: 32]),
                M_BASE_ADDR_INT[i*ADDR_WIDTH +: ADDR_WIDTH] | ({ADDR_WIDTH{1'b1}} >> (ADDR_WIDTH - M_ADDR_WIDTH[i*32 +: 32]))
            );
        end
    end

    for (i = 0; i < M_COUNT*M_REGIONS; i = i + 1) begin
        if ((M_BASE_ADDR_INT[i*ADDR_WIDTH +: ADDR_WIDTH] & (2**M_ADDR_WIDTH[i*32 +: 32]-1)) != 0) begin
            $display("Region not aligned:");
            $display("%2d (%2d): %x / %2d -- %x-%x",
                i/M_REGIONS, i%M_REGIONS,
                M_BASE_ADDR_INT[i*ADDR_WIDTH +: ADDR_WIDTH],
                M_ADDR_WIDTH[i*32 +: 32],
                M_BASE_ADDR_INT[i*ADDR_WIDTH +: ADDR_WIDTH] & ({ADDR_WIDTH{1'b1}} << M_ADDR_WIDTH[i*32 +: 32]),
                M_BASE_ADDR_INT[i*ADDR_WIDTH +: ADDR_WIDTH] | ({ADDR_WIDTH{1'b1}} >> (ADDR_WIDTH - M_ADDR_WIDTH[i*32 +: 32]))
            );
            $error("Error: address range not aligned (instance %m)");
            $finish;
        end
    end

    for (i = 0; i < M_COUNT*M_REGIONS; i = i + 1) begin
        for (j = i+1; j < M_COUNT*M_REGIONS; j = j + 1) begin
            if (M_ADDR_WIDTH[i*32 +: 32] && M_ADDR_WIDTH[j*32 +: 32]) begin
                if (((M_BASE_ADDR_INT[i*ADDR_WIDTH +: ADDR_WIDTH] & ({ADDR_WIDTH{1'b1}} << M_ADDR_WIDTH[i*32 +: 32])) <= (M_BASE_ADDR_INT[j*ADDR_WIDTH +: ADDR_WIDTH] | ({ADDR_WIDTH{1'b1}} >> (ADDR_WIDTH - M_ADDR_WIDTH[j*32 +: 32]))))
                        && ((M_BASE_ADDR_INT[j*ADDR_WIDTH +: ADDR_WIDTH] & ({ADDR_WIDTH{1'b1}} << M_ADDR_WIDTH[j*32 +: 32])) <= (M_BASE_ADDR_INT[i*ADDR_WIDTH +: ADDR_WIDTH] | ({ADDR_WIDTH{1'b1}} >> (ADDR_WIDTH - M_ADDR_WIDTH[i*32 +: 32]))))) begin
                    $display("Overlapping regions:");
                    $display("%2d (%2d): %x / %2d -- %x-%x",
                        i/M_REGIONS, i%M_REGIONS,
                        M_BASE_ADDR_INT[i*ADDR_WIDTH +: ADDR_WIDTH],
                        M_ADDR_WIDTH[i*32 +: 32],
                        M_BASE_ADDR_INT[i*ADDR_WIDTH +: ADDR_WIDTH] & ({ADDR_WIDTH{1'b1}} << M_ADDR_WIDTH[i*32 +: 32]),
                        M_BASE_ADDR_INT[i*ADDR_WIDTH +: ADDR_WIDTH] | ({ADDR_WIDTH{1'b1}} >> (ADDR_WIDTH - M_ADDR_WIDTH[i*32 +: 32]))
                    );
                    $display("%2d (%2d): %x / %2d -- %x-%x",
                        j/M_REGIONS, j%M_REGIONS,
                        M_BASE_ADDR_INT[j*ADDR_WIDTH +: ADDR_WIDTH],
                        M_ADDR_WIDTH[j*32 +: 32],
                        M_BASE_ADDR_INT[j*ADDR_WIDTH +: ADDR_WIDTH] & ({ADDR_WIDTH{1'b1}} << M_ADDR_WIDTH[j*32 +: 32]),
                        M_BASE_ADDR_INT[j*ADDR_WIDTH +: ADDR_WIDTH] | ({ADDR_WIDTH{1'b1}} >> (ADDR_WIDTH - M_ADDR_WIDTH[j*32 +: 32]))
                    );
                    $error("Error: address ranges overlap (instance %m)");
                    $finish;
                end
            end
        end
    end
end

localparam CL_M = (M_COUNT > 1) ? $clog2(M_COUNT) : 1;
localparam MAX_RD = 4;

initial begin
    if (S_COUNT != 1) begin
        $error("Error: axil_interconnect supports one master (instance %m)");
        $finish;
    end
end

function [CL_M:0] decode;
    input [ADDR_WIDTH-1:0] addr;
    input [2:0] prot;
    input is_read;
    integer di, dj;
    reg found;
    reg [CL_M-1:0] idx;
    begin
        found = 1'b0;
        idx = {CL_M{1'b0}};
        for (di = 0; di < M_COUNT; di = di + 1) begin
            for (dj = 0; dj < M_REGIONS; dj = dj + 1) begin
                if (M_ADDR_WIDTH[(di*M_REGIONS+dj)*32 +: 32] && (!M_SECURE[di] || !prot[1]) &&
                    ((is_read ? M_CONNECT_READ : M_CONNECT_WRITE) & (1 << (di*S_COUNT))) &&
                    (addr >> M_ADDR_WIDTH[(di*M_REGIONS+dj)*32 +: 32]) ==
                    (M_BASE_ADDR_INT[(di*M_REGIONS+dj)*ADDR_WIDTH +: ADDR_WIDTH] >> M_ADDR_WIDTH[(di*M_REGIONS+dj)*32 +: 32])) begin
                    idx = di;
                    found = 1'b1;
                end
            end
        end
        decode = {found, idx};
    end
endfunction

reg                  ar_pend;
reg [CL_M-1:0]       ar_sel;
reg [ADDR_WIDTH-1:0] ar_addr;
reg [2:0]            ar_prot;
reg [7:0]            ar_len;
reg [CL_M-1:0]       rd_sel;
reg [2:0]            rd_out;
reg [7:0]            len_q [0:MAX_RD-1];
reg [ID_WIDTH-1:0]   id_q  [0:MAX_RD-1];
reg [1:0]            len_wr, len_rd;
reg [7:0]            rd_beat;
reg                  rd_err;
reg [7:0]            rd_err_left;
reg [ID_WIDTH-1:0]   rd_err_id;

wire                 wr_act_w;
wire [CL_M:0]        ar_dec   = decode(s_axil_araddr[ADDR_WIDTH-1:0], s_axil_arprot[2:0], 1'b1);
wire                 ar_match = ar_dec[CL_M];
wire [CL_M-1:0]      ar_idx   = ar_dec[CL_M-1:0];
wire                 ar_ok    = !wr_act_w && !ar_pend && !rd_err &&
                                (ar_match ? (rd_out == 0 || (ar_idx == rd_sel && rd_out < MAX_RD))
                                          : (rd_out == 0));
wire                 ar_fire  = s_axil_arvalid[0] && ar_ok;

wire                 r_valid_m = (rd_out != 0) && m_axil_rvalid[rd_sel];
wire                 r_last_m  = (rd_beat == len_q[len_rd]);
wire                 r_fire_m  = !rd_err && r_valid_m && s_axil_rready[0];
wire                 r_done_m  = r_fire_m && r_last_m;

assign s_axil_arready = ar_ok;
assign s_axil_rvalid  = rd_err || r_valid_m;
assign s_axil_rdata   = rd_err ? {DATA_WIDTH{1'b0}} : m_axil_rdata[rd_sel*DATA_WIDTH +: DATA_WIDTH];
assign s_axil_rresp   = rd_err ? 2'b11 : m_axil_rresp[rd_sel*2 +: 2];
assign s_axil_rlast   = rd_err ? (rd_err_left == 8'd0) : r_last_m;
assign s_axil_rid     = rd_err ? rd_err_id : id_q[len_rd];

genvar g;
generate
    for (g = 0; g < M_COUNT; g = g + 1) begin : g_rd
        assign m_axil_araddr[g*ADDR_WIDTH +: ADDR_WIDTH] = ar_addr;
        assign m_axil_arprot[g*3 +: 3]                   = ar_prot;
        assign m_axil_arlen[g*8 +: 8]                    = ar_len;
        assign m_axil_arvalid[g]                         = ar_pend && (ar_sel == g);
        assign m_axil_rready[g]                          = !rd_err && (rd_out != 0) && (rd_sel == g) && s_axil_rready[0];
    end
endgenerate

always @(posedge clk) begin
    if (rst) begin
        ar_pend <= 1'b0;
        rd_out  <= 3'd0;
        len_wr  <= 2'd0;
        len_rd  <= 2'd0;
        rd_beat <= 8'd0;
        rd_err  <= 1'b0;
        rd_sel  <= {CL_M{1'b0}};
    end else begin
        if (ar_pend && m_axil_arready[ar_sel])
            ar_pend <= 1'b0;
        if (ar_fire) begin
            if (ar_match) begin
                ar_pend <= 1'b1;
                ar_sel  <= ar_idx;
                rd_sel  <= ar_idx;
                ar_addr <= s_axil_araddr[ADDR_WIDTH-1:0];
                ar_prot <= s_axil_arprot[2:0];
                ar_len  <= s_axil_arlen[7:0];
                len_q[len_wr] <= s_axil_arlen[7:0];
                id_q[len_wr]  <= s_axil_arid[ID_WIDTH-1:0];
                len_wr  <= len_wr + 1'b1;
            end else begin
                rd_err      <= 1'b1;
                rd_err_left <= s_axil_arlen[7:0];
                rd_err_id   <= s_axil_arid[ID_WIDTH-1:0];
            end
        end
        if (rd_err && s_axil_rready[0]) begin
            if (rd_err_left == 8'd0) rd_err <= 1'b0;
            else rd_err_left <= rd_err_left - 8'd1;
        end
        if (r_fire_m) begin
            if (r_last_m) begin
                rd_beat <= 8'd0;
                len_rd  <= len_rd + 1'b1;
            end else begin
                rd_beat <= rd_beat + 8'd1;
            end
        end
        case ({ar_fire && ar_match, r_done_m})
            2'b10: rd_out <= rd_out + 3'd1;
            2'b01: rd_out <= rd_out - 3'd1;
            default: ;
        endcase
    end
end

localparam MAX_WR = 4;
reg  [2:0]           wr_cnt;
reg                  wph;
reg                  aw_pend;
reg                  wr_drop;
reg [CL_M-1:0]       wr_sel;
reg [ADDR_WIDTH-1:0] aw_addr;
reg [2:0]            aw_prot;
reg [7:0]            aw_len;
reg [7:0]            w_beat;
reg [ID_WIDTH-1:0]   bid_q [0:MAX_WR-1];
reg [1:0]            bid_wr, bid_rd;

assign wr_act_w = (wr_cnt != 3'd0);

wire [CL_M:0]        aw_dec   = decode(s_axil_awaddr[ADDR_WIDTH-1:0], s_axil_awprot[2:0], 1'b0);
wire                 aw_same  = aw_dec[CL_M] && !wr_drop && (aw_dec[CL_M-1:0] == wr_sel);
wire                 aw_ok    = !ar_pend && !rd_err && (rd_out == 0) && !wph && !aw_pend &&
                                ((wr_cnt == 3'd0) || (aw_same && wr_cnt < MAX_WR));
wire                 aw_fire  = s_axil_awvalid[0] && aw_ok;
wire                 w_last   = (w_beat == aw_len);
wire                 w_ready  = wph && (wr_drop || m_axil_wready[wr_sel]);
wire                 w_fire   = s_axil_wvalid[0] && w_ready;
wire                 b_valid  = (wr_cnt != 3'd0) && (wr_drop ? !wph : m_axil_bvalid[wr_sel]);
wire                 b_fire   = b_valid && s_axil_bready[0];

assign s_axil_awready = aw_ok;
assign s_axil_wready  = w_ready;
assign s_axil_bvalid  = b_valid;
assign s_axil_bresp   = wr_drop ? 2'b11 : m_axil_bresp[wr_sel*2 +: 2];
assign s_axil_bid     = bid_q[bid_rd];

generate
    for (g = 0; g < M_COUNT; g = g + 1) begin : g_wr
        assign m_axil_awaddr[g*ADDR_WIDTH +: ADDR_WIDTH] = aw_addr;
        assign m_axil_awprot[g*3 +: 3]                   = aw_prot;
        assign m_axil_awlen[g*8 +: 8]                    = aw_len;
        assign m_axil_awvalid[g]                         = aw_pend && (wr_sel == g);
        assign m_axil_wdata[g*DATA_WIDTH +: DATA_WIDTH]  = s_axil_wdata[DATA_WIDTH-1:0];
        assign m_axil_wstrb[g*STRB_WIDTH +: STRB_WIDTH]  = s_axil_wstrb[STRB_WIDTH-1:0];
        assign m_axil_wlast[g]                           = w_last;
        assign m_axil_wvalid[g]                          = wph && !wr_drop && (wr_sel == g) && s_axil_wvalid[0];
        assign m_axil_bready[g]                          = (wr_cnt != 3'd0) && !wr_drop && (wr_sel == g) && s_axil_bready[0];
    end
endgenerate

always @(posedge clk) begin
    if (rst) begin
        wr_cnt  <= 3'd0;
        wph     <= 1'b0;
        aw_pend <= 1'b0;
        wr_drop <= 1'b0;
        w_beat  <= 8'd0;
        wr_sel  <= {CL_M{1'b0}};
        bid_wr  <= 2'd0;
        bid_rd  <= 2'd0;
    end else begin
        if (aw_pend && m_axil_awready[wr_sel])
            aw_pend <= 1'b0;
        if (aw_fire) begin
            wph     <= 1'b1;
            wr_drop <= !aw_dec[CL_M];
            aw_pend <= aw_dec[CL_M];
            wr_sel  <= aw_dec[CL_M-1:0];
            aw_addr <= s_axil_awaddr[ADDR_WIDTH-1:0];
            aw_prot <= s_axil_awprot[2:0];
            aw_len  <= s_axil_awlen[7:0];
            w_beat  <= 8'd0;
            bid_q[bid_wr] <= s_axil_awid[ID_WIDTH-1:0];
            bid_wr  <= bid_wr + 2'd1;
        end
        if (w_fire) begin
            if (w_last) wph <= 1'b0;
            else w_beat <= w_beat + 8'd1;
        end
        if (b_fire) begin
            bid_rd <= bid_rd + 2'd1;
            if (wr_drop) wr_drop <= 1'b0;
        end
        case ({aw_fire, b_fire})
            2'b10: wr_cnt <= wr_cnt + 3'd1;
            2'b01: wr_cnt <= wr_cnt - 3'd1;
            default: ;
        endcase
    end
end

endmodule
