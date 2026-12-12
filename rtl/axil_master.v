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

module axil_master #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 32,
    parameter STRB_WIDTH = (DATA_WIDTH/8),
    parameter LINE_WORDS = 4,
    parameter ID_WIDTH   = 3,
    parameter QDEPTH     = 4
)(
    input  wire                   clk,
    input  wire                   rstn,

    input  wire                   mem_req,
    input  wire                   mem_wen,
    input  wire                   mem_burst,
    input  wire                   mem_post,
    input  wire [ADDR_WIDTH-1:0]  mem_addr,
    input  wire [DATA_WIDTH-1:0]  mem_wdata,
    input  wire [LINE_WORDS*DATA_WIDTH-1:0] mem_wline,
    input  wire [STRB_WIDTH-1:0]  mem_wstrb,
    output reg  [DATA_WIDTH-1:0]  mem_rdata,
    output reg                    mem_rvalid,
    output reg  [$clog2(LINE_WORDS)-1:0] mem_rbeat,
    output reg                    mem_ready,
    output wire                   mem_busy,
    output wire                   mem_wr_out,

    input  wire                   q_req,
    input  wire [ADDR_WIDTH-1:0]  q_addr,
    input  wire [ID_WIDTH-1:0]    q_id,
    output wire                   q_gnt,
    output reg                    q_rvalid,
    output reg  [ID_WIDTH-1:0]    q_rid,
    output reg  [$clog2(LINE_WORDS)-1:0] q_rbeat,
    output reg                    q_rlast,

    output wire [$clog2(QDEPTH+1)-1:0] perf_q_cnt,
    output reg  [(1<<ID_WIDTH)-1:0] perf_q_out,
    output wire [2:0]             perf_wr_out,
    output wire                   perf_rd_busy,
    output wire                   perf_rd_start,
    output wire                   perf_wr_start,
    output wire                   perf_wait,

    output reg  [ID_WIDTH-1:0]    m_axil_awid,
    output reg  [ADDR_WIDTH-1:0]  m_axil_awaddr,
    output wire [2:0]             m_axil_awprot,
    output reg  [7:0]             m_axil_awlen,
    output reg                    m_axil_awvalid,
    input  wire                   m_axil_awready,
    output reg  [DATA_WIDTH-1:0]  m_axil_wdata,
    output reg  [STRB_WIDTH-1:0]  m_axil_wstrb,
    output reg                    m_axil_wlast,
    output reg                    m_axil_wvalid,
    input  wire                   m_axil_wready,
    input  wire [ID_WIDTH-1:0]    m_axil_bid,
    input  wire [1:0]             m_axil_bresp,
    input  wire                   m_axil_bvalid,
    output wire                   m_axil_bready,
    output reg  [ID_WIDTH-1:0]    m_axil_arid,
    output reg  [ADDR_WIDTH-1:0]  m_axil_araddr,
    output wire [2:0]             m_axil_arprot,
    output reg  [7:0]             m_axil_arlen,
    output reg                    m_axil_arvalid,
    input  wire                   m_axil_arready,
    input  wire [ID_WIDTH-1:0]    m_axil_rid,
    input  wire [DATA_WIDTH-1:0]  m_axil_rdata,
    input  wire [1:0]             m_axil_rresp,
    input  wire                   m_axil_rlast,
    input  wire                   m_axil_rvalid,
    output wire                   m_axil_rready
);

localparam BEAT_WIDTH = $clog2(LINE_WORDS);
localparam IDS        = 1 << ID_WIDTH;
localparam [7:0] BURST_LEN = LINE_WORDS - 1;
localparam [ID_WIDTH-1:0] ID_SINGLE = {ID_WIDTH{1'b0}};

assign m_axil_awprot = 3'b000;
assign m_axil_arprot = 3'b000;

localparam STATE_IDLE       = 3'd0;
localparam STATE_READ_ADDR  = 3'd1;
localparam STATE_READ_DATA  = 3'd2;
localparam STATE_READ_DONE  = 3'd5;
localparam STATE_WRITE_ADDR = 3'd3;
localparam STATE_WRITE_RESP = 3'd4;

reg [2:0] state;

reg [$clog2(QDEPTH+1)-1:0] q_cnt;
reg [BEAT_WIDTH-1:0]       q_beat [0:IDS-1];
wire                       ar_free = !m_axil_arvalid || m_axil_arready;
assign q_gnt = q_req && (state == STATE_IDLE) && !mem_req && (q_cnt < QDEPTH) && ar_free;

assign mem_busy = (state != STATE_IDLE) || (q_cnt != 0);

reg  [2:0] wr_out;
reg        post_reg;
assign m_axil_bready = (wr_out != 3'd0);
assign mem_wr_out    = (wr_out != 3'd0);
wire   b_fire        = m_axil_bvalid && m_axil_bready;
wire   wr_start      = (state == STATE_IDLE) && mem_req && mem_wen && q_cnt == 0 &&
                       !m_axil_arvalid && (mem_post || wr_out == 3'd0);

reg                   burst_reg;
reg [BEAT_WIDTH-1:0]  beat_reg;
reg [LINE_WORDS*DATA_WIDTH-1:0] wline_reg;

wire last_beat = !burst_reg || (beat_reg == BURST_LEN[BEAT_WIDTH-1:0]);
wire [BEAT_WIDTH-1:0] next_beat = beat_reg + 1'b1;

wire r_queued  = m_axil_rid != ID_SINGLE;
assign m_axil_rready = (state == STATE_READ_DATA) || (q_cnt != 0);
wire r_fire    = m_axil_rvalid && m_axil_rready;
wire r_single  = r_fire && !r_queued && (state == STATE_READ_DATA);
wire q_last    = r_fire && r_queued && (q_beat[m_axil_rid] == BURST_LEN[BEAT_WIDTH-1:0]);

wire single_go = (state == STATE_IDLE) && mem_req && q_cnt == 0 && !m_axil_arvalid &&
                 (!mem_wen || wr_start);
assign perf_q_cnt    = q_cnt;
assign perf_wr_out   = wr_out;
assign perf_rd_busy  = (state == STATE_READ_ADDR) || (state == STATE_READ_DATA) ||
                       (state == STATE_READ_DONE);
assign perf_rd_start = single_go && !mem_wen;
assign perf_wr_start = wr_start;
assign perf_wait     = (state == STATE_IDLE) && mem_req && !single_go;

integer k;

always @(posedge clk) begin
    if (~rstn) begin
        state          <= STATE_IDLE;
        m_axil_arid    <= ID_SINGLE;
        m_axil_araddr  <= {ADDR_WIDTH{1'b0}};
        m_axil_arlen   <= 8'd0;
        m_axil_arvalid <= 1'b0;
        m_axil_awid    <= ID_SINGLE;
        m_axil_awaddr  <= {ADDR_WIDTH{1'b0}};
        m_axil_awlen   <= 8'd0;
        m_axil_awvalid <= 1'b0;
        m_axil_wdata   <= {DATA_WIDTH{1'b0}};
        m_axil_wstrb   <= {STRB_WIDTH{1'b0}};
        m_axil_wlast   <= 1'b0;
        m_axil_wvalid  <= 1'b0;
        wr_out         <= 3'd0;
        post_reg       <= 1'b0;
        mem_rdata      <= {DATA_WIDTH{1'b0}};
        mem_rvalid     <= 1'b0;
        mem_rbeat      <= {BEAT_WIDTH{1'b0}};
        mem_ready      <= 1'b0;
        burst_reg      <= 1'b0;
        beat_reg       <= {BEAT_WIDTH{1'b0}};
        wline_reg      <= {LINE_WORDS*DATA_WIDTH{1'b0}};
        q_cnt          <= 0;
        q_rvalid       <= 1'b0;
        q_rid          <= {ID_WIDTH{1'b0}};
        perf_q_out     <= {IDS{1'b0}};
        q_rbeat        <= {BEAT_WIDTH{1'b0}};
        q_rlast        <= 1'b0;
        for (k = 0; k < IDS; k = k + 1) q_beat[k] <= {BEAT_WIDTH{1'b0}};
    end else begin
        mem_ready  <= 1'b0;
        mem_rvalid <= 1'b0;
        q_rvalid   <= 1'b0;
        q_rlast    <= 1'b0;

        if (m_axil_arvalid && m_axil_arready && state == STATE_IDLE)
            m_axil_arvalid <= 1'b0;
        if (q_last) perf_q_out[m_axil_rid] <= 1'b0;
        if (q_gnt) begin
            perf_q_out[q_id] <= 1'b1;
            m_axil_arid    <= q_id;
            m_axil_araddr  <= q_addr;
            m_axil_arlen   <= BURST_LEN;
            m_axil_arvalid <= 1'b1;
        end
        if (r_fire && r_queued) begin
            mem_rdata <= m_axil_rdata;
            q_rvalid  <= 1'b1;
            q_rid     <= m_axil_rid;
            q_rbeat   <= q_beat[m_axil_rid];
            q_rlast   <= (q_beat[m_axil_rid] == BURST_LEN[BEAT_WIDTH-1:0]);
            q_beat[m_axil_rid] <= q_beat[m_axil_rid] + 1'b1;
        end
        case ({q_gnt, q_last})
            2'b10: q_cnt <= q_cnt + 1'b1;
            2'b01: q_cnt <= q_cnt - 1'b1;
            default: ;
        endcase
        case ({wr_start, b_fire})
            2'b10: wr_out <= wr_out + 3'd1;
            2'b01: wr_out <= wr_out - 3'd1;
            default: ;
        endcase

        case (state)
            STATE_IDLE: begin
                if (mem_req && q_cnt == 0 && !m_axil_arvalid && (!mem_wen || wr_start)) begin
                    burst_reg <= mem_burst;
                    beat_reg  <= {BEAT_WIDTH{1'b0}};
                    post_reg  <= mem_post;

                    if (mem_wen) begin
                        m_axil_awid    <= ID_SINGLE;
                        m_axil_awaddr  <= mem_addr;
                        m_axil_awlen   <= mem_burst ? BURST_LEN : 8'd0;
                        m_axil_awvalid <= 1'b1;
                        m_axil_wdata   <= mem_burst ? mem_wline[DATA_WIDTH-1:0] : mem_wdata;
                        m_axil_wstrb   <= mem_burst ? {STRB_WIDTH{1'b1}} : mem_wstrb;
                        m_axil_wlast   <= !mem_burst;
                        m_axil_wvalid  <= 1'b1;
                        wline_reg      <= mem_wline;
                        state <= STATE_WRITE_ADDR;
                    end else begin
                        m_axil_arid    <= ID_SINGLE;
                        m_axil_araddr  <= mem_addr;
                        m_axil_arlen   <= mem_burst ? BURST_LEN : 8'd0;
                        m_axil_arvalid <= 1'b1;
                        state <= STATE_READ_ADDR;
                    end
                end
            end

            STATE_READ_ADDR: begin
                if (m_axil_arready) begin
                    m_axil_arvalid <= 1'b0;
                    state <= STATE_READ_DATA;
                end
            end

            STATE_READ_DATA: begin
                if (r_single) begin
                    mem_rdata  <= m_axil_rdata;
                    mem_rvalid <= 1'b1;
                    mem_rbeat  <= beat_reg;
                    beat_reg   <= next_beat;
                    if (last_beat) begin
                        state <= STATE_READ_DONE;
                    end
                end
            end

            STATE_READ_DONE: begin
                mem_ready <= 1'b1;
                state <= STATE_IDLE;
            end

            STATE_WRITE_ADDR: begin
                if (m_axil_awready) begin
                    m_axil_awvalid <= 1'b0;
                end
                if (m_axil_wvalid && m_axil_wready) begin
                    if (last_beat) begin
                        m_axil_wvalid <= 1'b0;
                        m_axil_wlast  <= 1'b0;
                    end else begin
                        m_axil_wdata <= wline_reg[next_beat*DATA_WIDTH +: DATA_WIDTH];
                        m_axil_wlast <= (next_beat == BURST_LEN[BEAT_WIDTH-1:0]);
                        beat_reg     <= next_beat;
                    end
                end
                if ((m_axil_awready || !m_axil_awvalid) &&
                    ((m_axil_wready && last_beat) || !m_axil_wvalid)) begin
                    if (post_reg) begin
                        mem_ready <= 1'b1;
                        state <= STATE_IDLE;
                    end else begin
                        state <= STATE_WRITE_RESP;
                    end
                end
            end

            STATE_WRITE_RESP: begin
                if (wr_out == 3'd0 || (wr_out == 3'd1 && b_fire)) begin
                    mem_ready <= 1'b1;
                    state <= STATE_IDLE;
                end
            end

            default: state <= STATE_IDLE;
        endcase
    end
end

endmodule
