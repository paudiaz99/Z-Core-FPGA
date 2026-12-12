/*
Copyright (c) 2025-2026 Pau Díaz Cuesta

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

module z_core_data_cache #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 32,
    parameter SETS       = 1024,
    parameter LINE_WORDS = 4,
    parameter MSHR_DEFER_EN = 0
)(
    input  wire clk,
    input  wire rstn,
    input  wire clean_req,
    output wire clean_done,
    input  wire wen,
    input  wire cs,
    input  wire defer_miss,
    input  wire [3:0] strb,
    input  wire refill_complete,
    input  wire pipeline_enable,
    input  wire write_buffer_forward,
    input  wire write_buffer_full,

    input  wire [ADDR_WIDTH-1:0] addr,
    input  wire [DATA_WIDTH-1:0] data_in,
    input  wire [LINE_WORDS*DATA_WIDTH-1:0] wb_line_in,

    input  wire refill_beat_valid,
    input  wire refill_line_load,
    input  wire [LINE_WORDS*DATA_WIDTH-1:0] refill_line_data,
    input  wire [1:0] refill_beat,
    input  wire [DATA_WIDTH-1:0] refill_data,

    output wire [DATA_WIDTH-1:0] data_out,
    output wire cache_hit_comb,
    output reg  dirty_writeback_enabled,
    output reg  [ADDR_WIDTH-1:0] dirty_writeback_addr,
    output wire [LINE_WORDS*DATA_WIDTH-1:0] dirty_writeback_line,
    output wire [LINE_WORDS*DATA_WIDTH-1:0] refill_line_out,
    output reg  request_refill,
    output wire [ADDR_WIDTH-1:0] refill_addr,
    output wire cache_flush_done
);

localparam LINE_BITS        = LINE_WORDS * DATA_WIDTH;
wire allow_miss = (MSHR_DEFER_EN == 0) || !defer_miss;
localparam WB               = $clog2(LINE_WORDS);
localparam CACHE_DEPTH      = SETS;
localparam CACHE_ADDR_WIDTH = $clog2(SETS);
localparam CACHE_TAG_WIDTH  = ADDR_WIDTH - 2 - WB - CACHE_ADDR_WIDTH;
localparam OFS              = 2 + WB;

localparam [CACHE_TAG_WIDTH-1:0] TAG_INV = {CACHE_TAG_WIDTH{1'b1}};
(* ramstyle = "M9K" *) reg [CACHE_TAG_WIDTH-1:0] tags_way0 [CACHE_DEPTH-1:0];
(* ramstyle = "M9K" *) reg [CACHE_TAG_WIDTH-1:0] tags_way1 [CACHE_DEPTH-1:0];
(* ramstyle = "M9K" *) reg dirty_bits_way0 [CACHE_DEPTH-1:0];
(* ramstyle = "M9K" *) reg dirty_bits_way1 [CACHE_DEPTH-1:0];
(* ramstyle = "M9K" *) reg lru_bits_way0   [CACHE_DEPTH-1:0];
(* ramstyle = "M9K" *) reg lru_bits_way1   [CACHE_DEPTH-1:0];

reg [CACHE_ADDR_WIDTH:0] flush_cnt;
wire flush_running = ~flush_cnt[CACHE_ADDR_WIDTH];
assign cache_flush_done = ~flush_running;

reg [DATA_WIDTH-1:0]       refill_buffer_data;
reg [3:0]                  refill_buffer_mask;
reg [WB-1:0]               refill_word_q;
reg                        refill_buffer_set;
reg                        refill_wen;
reg [CACHE_ADDR_WIDTH-1:0] refill_index_q;
reg [CACHE_TAG_WIDTH-1:0]  refill_tag_q;
reg [LINE_BITS-1:0]        refill_line_q;
assign refill_line_out = refill_line_q;
assign refill_addr = {refill_tag_q, refill_index_q, {OFS{1'b0}}};

always @(posedge clk)
    if (refill_line_load === 1'b1) refill_line_q <= refill_line_data;
    else if (refill_beat_valid) refill_line_q[refill_beat*DATA_WIDTH +: DATA_WIDTH] <= refill_data;

localparam CLEAN_IDLE=0, CLEAN_READ=1, CLEAN_EMIT=2, CLEAN_WAIT=3, CLEAN_DONE=4;
reg [2:0] clean_state;
reg [CACHE_ADDR_WIDTH-1:0] clean_index;
reg clean_way;
wire clean_active = clean_state != CLEAN_IDLE;
wire metadata_enable = pipeline_enable || clean_state == CLEAN_READ;
assign clean_done = clean_state == CLEAN_DONE;

wire [CACHE_TAG_WIDTH-1:0] tag_0_r, tag_1_r;
wire valid_0_r, valid_1_r, dirty_0_r, dirty_1_r, lru_0_r, lru_1_r;
reg  [CACHE_TAG_WIDTH-1:0] tag_way_0_q, tag_way_1_q;
reg  meta_ok_q, dirty_way_0_q, dirty_way_1_q, lru_way_0_q, lru_way_1_q;
reg  [ADDR_WIDTH-1:0] data_addr_q;

wire [CACHE_ADDR_WIDTH-1:0] index_addr = clean_active ? clean_index : addr[OFS +: CACHE_ADDR_WIDTH];
wire [CACHE_TAG_WIDTH-1:0]  tag_addr_q   = data_addr_q[ADDR_WIDTH-1 -: CACHE_TAG_WIDTH];
wire [CACHE_ADDR_WIDTH-1:0] index_addr_q = data_addr_q[OFS +: CACHE_ADDR_WIDTH];
wire [WB-1:0]               word_addr_q  = data_addr_q[2 +: WB];

wire set_one_hit = valid_0_r && tag_0_r == tag_addr_q;
wire set_two_hit = valid_1_r && tag_1_r == tag_addr_q;
assign cache_hit_comb = (set_one_hit || set_two_hit) && cs && ~flush_running;
wire set_to_write_on_hit = set_one_hit ? 1'b0 : 1'b1;

wire empty_slot = !valid_0_r || !valid_1_r;
wire set_to_write_on_miss = empty_slot ? (valid_0_r ? 1'b1 : 1'b0) : (lru_0_r ? 1'b0 : 1'b1);

wire [DATA_WIDTH-1:0] mask = {{8{strb[3]}}, {8{strb[2]}}, {8{strb[1]}}, {8{strb[0]}}};

reg                  wr_way0 [0:LINE_WORDS-1];
reg                  wr_way1 [0:LINE_WORDS-1];
reg [DATA_WIDTH-1:0] wr_word [0:LINE_WORDS-1];
reg [3:0]            wr_be   [0:LINE_WORDS-1];
reg [CACHE_ADDR_WIDTH-1:0] wr_index;
reg                  rd_en;
reg [LINE_BITS-1:0]  rd_line0_q, rd_line1_q;

genvar g;
generate
    for (g = 0; g < LINE_WORDS; g = g + 1) begin : w
        (* ramstyle = "no_rw_check" *) reg [DATA_WIDTH-1:0] way0 [CACHE_DEPTH-1:0];
        (* ramstyle = "no_rw_check" *) reg [DATA_WIDTH-1:0] way1 [CACHE_DEPTH-1:0];
        integer b;
        always @(posedge clk) begin
            for (b = 0; b < 4; b = b + 1) begin
                if (wr_way0[g] && wr_be[g][b]) way0[wr_index][8*b +: 8] <= wr_word[g][8*b +: 8];
                if (wr_way1[g] && wr_be[g][b]) way1[wr_index][8*b +: 8] <= wr_word[g][8*b +: 8];
            end
            if (rd_en) begin
                rd_line0_q[g*DATA_WIDTH +: DATA_WIDTH] <= way0[index_addr_q];
                rd_line1_q[g*DATA_WIDTH +: DATA_WIDTH] <= way1[index_addr_q];
            end
        end
    end
endgenerate

reg              rd_way_q;
reg [WB-1:0]     rd_word_q;
reg [DATA_WIDTH-1:0] rd_mask_q;
wire [LINE_BITS-1:0] rd_line_sel = rd_way_q ? rd_line1_q : rd_line0_q;
assign data_out = rd_line_sel[rd_word_q*DATA_WIDTH +: DATA_WIDTH] & rd_mask_q;
assign dirty_writeback_line = rd_line_sel;

integer k;
always @* begin
    for (k = 0; k < LINE_WORDS; k = k + 1) begin
        wr_way0[k] = 1'b0; wr_way1[k] = 1'b0; wr_word[k] = {DATA_WIDTH{1'b0}}; wr_be[k] = 4'h0;
    end
    wr_index = index_addr_q;
    rd_en = 1'b0;

    if (!rstn || flush_running) begin
    end else if (clean_req === 1'b1 || clean_active) begin
        rd_en = (clean_state == CLEAN_EMIT) && !write_buffer_full;
    end else if (refill_complete) begin
        wr_index = refill_index_q;
        for (k = 0; k < LINE_WORDS; k = k + 1) begin
            wr_way0[k] = (refill_buffer_set == 1'b0);
            wr_way1[k] = (refill_buffer_set == 1'b1);
            wr_be[k]   = 4'hF;
            wr_word[k] = (refill_wen && k == refill_word_q)
                       ? ((refill_line_q[k*DATA_WIDTH +: DATA_WIDTH] & ~{{8{refill_buffer_mask[3]}}, {8{refill_buffer_mask[2]}}, {8{refill_buffer_mask[1]}}, {8{refill_buffer_mask[0]}}})
                          | refill_buffer_data)
                       : refill_line_q[k*DATA_WIDTH +: DATA_WIDTH];
        end
    end else if (cs && cache_hit_comb) begin
        if (wen) begin
            wr_way0[word_addr_q] = (set_to_write_on_hit == 1'b0);
            wr_way1[word_addr_q] = (set_to_write_on_hit == 1'b1);
            wr_word[word_addr_q] = data_in;
            wr_be[word_addr_q]   = strb;
        end else begin
            rd_en = 1'b1;
        end
    end else if (cs && !request_refill && !write_buffer_full && allow_miss) begin
        rd_en = 1'b1;
        if (write_buffer_forward) begin
            for (k = 0; k < LINE_WORDS; k = k + 1) begin
                wr_way0[k] = (set_to_write_on_miss == 1'b0);
                wr_way1[k] = (set_to_write_on_miss == 1'b1);
                wr_be[k]   = 4'hF;
                wr_word[k] = wb_line_in[k*DATA_WIDTH +: DATA_WIDTH];
            end
        end
    end
end

always @(posedge clk) begin
    dirty_writeback_enabled <= 1'b0;
    if (!rstn) begin
        clean_state <= CLEAN_IDLE;
        clean_index <= 0;
        clean_way <= 0;
        flush_cnt <= {(CACHE_ADDR_WIDTH+1){1'b0}};
        request_refill <= 1'b0;
        refill_index_q <= {CACHE_ADDR_WIDTH{1'b0}};
        refill_tag_q   <= {CACHE_TAG_WIDTH{1'b0}};
        rd_way_q <= 1'b0;
        rd_word_q <= {WB{1'b0}};
        rd_mask_q <= {DATA_WIDTH{1'b0}};
    end else if (flush_running) begin
        tags_way0[flush_cnt[CACHE_ADDR_WIDTH-1:0]] <= TAG_INV;
        tags_way1[flush_cnt[CACHE_ADDR_WIDTH-1:0]] <= TAG_INV;
        dirty_bits_way0[flush_cnt[CACHE_ADDR_WIDTH-1:0]] <= 1'b0;
        dirty_bits_way1[flush_cnt[CACHE_ADDR_WIDTH-1:0]] <= 1'b0;
        lru_bits_way0[flush_cnt[CACHE_ADDR_WIDTH-1:0]]   <= 1'b0;
        lru_bits_way1[flush_cnt[CACHE_ADDR_WIDTH-1:0]]   <= 1'b0;
        flush_cnt <= flush_cnt + 1'b1;
    end else if (clean_req === 1'b1 || clean_active) begin
        case (clean_state)
            CLEAN_IDLE: begin
                clean_index <= 0;
                clean_way <= 0;
                clean_state <= CLEAN_READ;
            end
            CLEAN_READ: clean_state <= CLEAN_EMIT;
            CLEAN_EMIT: if (!write_buffer_full) begin
                dirty_writeback_enabled <= clean_way ? (valid_1_r && dirty_1_r)
                                                     : (valid_0_r && dirty_0_r);
                dirty_writeback_addr <= {(clean_way ? tag_1_r : tag_0_r), clean_index, {OFS{1'b0}}};
                rd_way_q <= clean_way;
                if (clean_way) dirty_bits_way1[index_addr_q] <= 1'b0;
                else           dirty_bits_way0[index_addr_q] <= 1'b0;
                clean_state <= CLEAN_WAIT;
            end
            CLEAN_WAIT: begin
                clean_way <= !clean_way;
                if (clean_way && clean_index == CACHE_DEPTH-1)
                    clean_state <= CLEAN_DONE;
                else begin
                    if (clean_way) clean_index <= clean_index + 1'b1;
                    clean_state <= CLEAN_READ;
                end
            end
            CLEAN_DONE: if (clean_req !== 1'b1) clean_state <= CLEAN_IDLE;
            default: clean_state <= CLEAN_IDLE;
        endcase
    end else if (refill_complete) begin
        request_refill <= 1'b0;
        if (refill_buffer_set == 1'b0) begin
            tags_way0[refill_index_q] <= refill_tag_q;
            dirty_bits_way0[refill_index_q] <= refill_wen;
            lru_bits_way0[refill_index_q] <= 1'b0;
            lru_bits_way1[refill_index_q] <= 1'b1;
        end else begin
            tags_way1[refill_index_q] <= refill_tag_q;
            dirty_bits_way1[refill_index_q] <= refill_wen;
            lru_bits_way1[refill_index_q] <= 1'b0;
            lru_bits_way0[refill_index_q] <= 1'b1;
        end
    end else if (cs && cache_hit_comb) begin
        if (set_to_write_on_hit == 1'b0) begin
            if (wen) dirty_bits_way0[index_addr_q] <= 1'b1;
            lru_bits_way0[index_addr_q] <= 1'b0;
            lru_bits_way1[index_addr_q] <= 1'b1;
        end else begin
            if (wen) dirty_bits_way1[index_addr_q] <= 1'b1;
            lru_bits_way1[index_addr_q] <= 1'b0;
            lru_bits_way0[index_addr_q] <= 1'b1;
        end
        if (!wen) begin
            rd_way_q  <= set_to_write_on_hit;
            rd_word_q <= word_addr_q;
            rd_mask_q <= mask;
        end
    end else if (cs && !request_refill && !write_buffer_full && allow_miss) begin
        dirty_writeback_enabled <= set_to_write_on_miss ? (valid_1_r && dirty_1_r) : (valid_0_r && dirty_0_r);
        dirty_writeback_addr <= {(set_to_write_on_miss ? tag_1_r : tag_0_r), index_addr_q, {OFS{1'b0}}};
        rd_way_q <= set_to_write_on_miss;
        if (write_buffer_forward) begin
            if (set_to_write_on_miss == 1'b0) begin
                tags_way0[index_addr_q] <= tag_addr_q;
                dirty_bits_way0[index_addr_q] <= 1'b1;
                lru_bits_way0[index_addr_q] <= 1'b0;
                lru_bits_way1[index_addr_q] <= 1'b1;
            end else begin
                tags_way1[index_addr_q] <= tag_addr_q;
                dirty_bits_way1[index_addr_q] <= 1'b1;
                lru_bits_way1[index_addr_q] <= 1'b0;
                lru_bits_way0[index_addr_q] <= 1'b1;
            end
        end else begin
            refill_index_q     <= index_addr_q;
            refill_tag_q       <= tag_addr_q;
            refill_buffer_data <= data_in & mask;
            refill_buffer_mask <= wen ? strb : 4'h0;
            refill_word_q      <= word_addr_q;
            refill_buffer_set  <= set_to_write_on_miss;
            refill_wen         <= wen;
            request_refill     <= 1'b1;
        end
    end
end

wire refill_lookup_same = pipeline_enable ? (index_addr == refill_index_q)
                                          : (index_addr_q == refill_index_q);
wire held_refill = refill_complete && !metadata_enable && refill_lookup_same;
wire refill_to_same_index_w0 = refill_complete && refill_lookup_same && (refill_buffer_set == 1'b0);
wire refill_to_same_index_w1 = refill_complete && refill_lookup_same && (refill_buffer_set == 1'b1);

wire wb_forward_write = !flush_running && !refill_complete && cs &&
                        !cache_hit_comb && !request_refill &&
                        !write_buffer_full && write_buffer_forward && allow_miss;
wire wbfwd_to_same_index_w0 = wb_forward_write && (!pipeline_enable || index_addr == index_addr_q) &&
                              (set_to_write_on_miss == 1'b0);
wire wbfwd_to_same_index_w1 = wb_forward_write && (!pipeline_enable || index_addr == index_addr_q) &&
                              (set_to_write_on_miss == 1'b1);

wire hit_update = !flush_running && !refill_complete && cs && cache_hit_comb;
wire hit_to_same_index = hit_update && (!pipeline_enable || index_addr == index_addr_q);
wire hit_write_to_same_index_w0 = hit_to_same_index && (set_to_write_on_hit == 1'b0);
wire hit_write_to_same_index_w1 = hit_to_same_index && (set_to_write_on_hit == 1'b1);

always @(posedge clk) begin
    if (metadata_enable) begin
        tag_way_0_q <= tags_way0[index_addr];
        tag_way_1_q <= tags_way1[index_addr];
    end
end

always @(posedge clk) begin
    if (!rstn) begin
        data_addr_q <= {ADDR_WIDTH{1'b0}};
        meta_ok_q <= 1'b0;
    end else if (metadata_enable) begin
        meta_ok_q     <= ~flush_running;
        dirty_way_0_q <= dirty_bits_way0[index_addr];
        dirty_way_1_q <= dirty_bits_way1[index_addr];
        lru_way_0_q   <= lru_bits_way0[index_addr];
        lru_way_1_q   <= lru_bits_way1[index_addr];
        data_addr_q   <= clean_active ? {{(ADDR_WIDTH-CACHE_ADDR_WIDTH-OFS){1'b0}}, clean_index, {OFS{1'b0}}} : addr;
    end
end

reg                       refill_bypass_w0_q, refill_bypass_w1_q, refill_bypass_wen_q;
reg [CACHE_TAG_WIDTH-1:0] refill_bypass_tag_q;
reg                       hit_bypass_w0_q, hit_bypass_w1_q, hit_bypass_dirty_q;
reg                       wbfwd_bypass_w0_q, wbfwd_bypass_w1_q;
reg [CACHE_TAG_WIDTH-1:0] wbfwd_bypass_tag_q;
wire                      shadow_keep = !metadata_enable;

always @(posedge clk) begin
    if (!rstn) begin
        refill_bypass_w0_q <= 1'b0; refill_bypass_w1_q <= 1'b0; refill_bypass_wen_q <= 1'b0;
        hit_bypass_w0_q <= 1'b0; hit_bypass_w1_q <= 1'b0; hit_bypass_dirty_q <= 1'b0;
        wbfwd_bypass_w0_q <= 1'b0; wbfwd_bypass_w1_q <= 1'b0;
    end else begin
        if (metadata_enable || held_refill || hit_to_same_index || wb_forward_write) begin
            if (refill_to_same_index_w0 || refill_to_same_index_w1) begin
                refill_bypass_w0_q  <= refill_to_same_index_w0;
                refill_bypass_w1_q  <= refill_to_same_index_w1;
                refill_bypass_wen_q <= refill_wen;
                refill_bypass_tag_q <= refill_tag_q;
                hit_bypass_w0_q   <= shadow_keep && refill_to_same_index_w1 && hit_bypass_w0_q;
                hit_bypass_w1_q   <= shadow_keep && refill_to_same_index_w0 && hit_bypass_w1_q;
                wbfwd_bypass_w0_q <= shadow_keep && refill_to_same_index_w1 && wbfwd_bypass_w0_q;
                wbfwd_bypass_w1_q <= shadow_keep && refill_to_same_index_w0 && wbfwd_bypass_w1_q;
            end else if (wbfwd_to_same_index_w0 || wbfwd_to_same_index_w1) begin
                wbfwd_bypass_w0_q  <= wbfwd_to_same_index_w0;
                wbfwd_bypass_w1_q  <= wbfwd_to_same_index_w1;
                wbfwd_bypass_tag_q <= tag_addr_q;
                refill_bypass_w0_q <= shadow_keep && wbfwd_to_same_index_w1 && refill_bypass_w0_q;
                refill_bypass_w1_q <= shadow_keep && wbfwd_to_same_index_w0 && refill_bypass_w1_q;
                hit_bypass_w0_q    <= shadow_keep && wbfwd_to_same_index_w1 && hit_bypass_w0_q;
                hit_bypass_w1_q    <= shadow_keep && wbfwd_to_same_index_w0 && hit_bypass_w1_q;
            end else if (hit_write_to_same_index_w0 || hit_write_to_same_index_w1) begin
                hit_bypass_w0_q    <= hit_write_to_same_index_w0;
                hit_bypass_w1_q    <= hit_write_to_same_index_w1;
                hit_bypass_dirty_q <= wen | (hit_write_to_same_index_w0 ? dirty_0_r : dirty_1_r);
                if (metadata_enable && index_addr != index_addr_q) begin
                    refill_bypass_w0_q <= 1'b0; refill_bypass_w1_q <= 1'b0;
                    wbfwd_bypass_w0_q <= 1'b0; wbfwd_bypass_w1_q <= 1'b0;
                end
            end else if (metadata_enable) begin
                refill_bypass_w0_q <= 1'b0; refill_bypass_w1_q <= 1'b0;
                hit_bypass_w0_q <= 1'b0; hit_bypass_w1_q <= 1'b0;
                wbfwd_bypass_w0_q <= 1'b0; wbfwd_bypass_w1_q <= 1'b0;
            end
        end
    end
end

assign tag_0_r   = refill_bypass_w0_q ? refill_bypass_tag_q
                 : wbfwd_bypass_w0_q  ? wbfwd_bypass_tag_q : tag_way_0_q;
assign tag_1_r   = refill_bypass_w1_q ? refill_bypass_tag_q
                 : wbfwd_bypass_w1_q  ? wbfwd_bypass_tag_q : tag_way_1_q;
assign valid_0_r = (refill_bypass_w0_q || wbfwd_bypass_w0_q) ? 1'b1 : (meta_ok_q && tag_way_0_q != TAG_INV);
assign valid_1_r = (refill_bypass_w1_q || wbfwd_bypass_w1_q) ? 1'b1 : (meta_ok_q && tag_way_1_q != TAG_INV);
assign dirty_0_r = hit_bypass_w0_q    ? hit_bypass_dirty_q
                 : refill_bypass_w0_q ? refill_bypass_wen_q
                 : wbfwd_bypass_w0_q  ? 1'b1 : dirty_way_0_q;
assign dirty_1_r = hit_bypass_w1_q    ? hit_bypass_dirty_q
                 : refill_bypass_w1_q ? refill_bypass_wen_q
                 : wbfwd_bypass_w1_q  ? 1'b1 : dirty_way_1_q;
assign lru_0_r   = hit_bypass_w0_q    ? 1'b0
                 : hit_bypass_w1_q    ? 1'b1
                 : refill_bypass_w0_q ? 1'b0
                 : refill_bypass_w1_q ? 1'b1
                 : wbfwd_bypass_w0_q  ? 1'b0
                 : wbfwd_bypass_w1_q  ? 1'b1 : lru_way_0_q;
assign lru_1_r   = hit_bypass_w1_q    ? 1'b0
                 : hit_bypass_w0_q    ? 1'b1
                 : refill_bypass_w1_q ? 1'b0
                 : refill_bypass_w0_q ? 1'b1
                 : wbfwd_bypass_w1_q  ? 1'b0
                 : wbfwd_bypass_w0_q  ? 1'b1 : lru_way_1_q;

endmodule
