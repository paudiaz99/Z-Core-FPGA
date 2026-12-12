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

module z_core_instr_cache #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 32,
    parameter SETS       = 1024,
    parameter WAYS       = 2,
    parameter LINE_WORDS = 4
) (
    input  wire                    clk,
    input  wire                    rstn,
    input  wire                    invalidate,

    input  wire [ADDR_WIDTH-1:0]   addr_rd,
    output wire [ADDR_WIDTH-1:0]   addr_rd_d,
    output wire [DATA_WIDTH-1:0]   data_out,
    output wire                    valid,
    output wire                    cache_hit,
    output wire                    cache_miss,

    input  wire                    fill_wen,
    input  wire [ADDR_WIDTH-1:0]   fill_addr,
    input  wire [DATA_WIDTH-1:0]   fill_data,
    input  wire                    fill_last,

    input  wire [ADDR_WIDTH-1:0]   probe_addr,
    output wire                    probe_hit
);

    localparam WB    = $clog2(LINE_WORDS);
    localparam SB    = $clog2(SETS);
    localparam TW    = ADDR_WIDTH - 2 - WB - SB;
    localparam DEPTH = SETS * LINE_WORDS;

    wire [TW-1:0]    tag_rd  = addr_rd[ADDR_WIDTH-1 -: TW];
    wire [SB-1:0]    set_rd  = addr_rd[2+WB +: SB];
    wire [SB+WB-1:0] didx_rd = addr_rd[2 +: SB+WB];

    wire [TW-1:0]    tag_wr  = fill_addr[ADDR_WIDTH-1 -: TW];
    wire [SB-1:0]    set_wr  = fill_addr[2+WB +: SB];
    wire [SB+WB-1:0] didx_wr = fill_addr[2 +: SB+WB];

    wire [TW-1:0]    tag_pr  = probe_addr[ADDR_WIDTH-1 -: TW];
    wire [SB-1:0]    set_pr  = probe_addr[2+WB +: SB];

    localparam [TW-1:0] TAG_INV = {TW{1'b1}};

    (* ramstyle = "no_rw_check" *) reg [DATA_WIDTH-1:0] data0 [0:DEPTH-1];
    (* ramstyle = "no_rw_check" *) reg [DATA_WIDTH-1:0] data1 [0:DEPTH-1];
    (* ramstyle = "no_rw_check" *) reg [TW-1:0]         tag0  [0:SETS-1];
    (* ramstyle = "no_rw_check" *) reg [TW-1:0]         tag1  [0:SETS-1];
    (* ramstyle = "no_rw_check" *) reg [TW-1:0]         ptag0 [0:SETS-1];
    (* ramstyle = "no_rw_check" *) reg [TW-1:0]         ptag1 [0:SETS-1];
    reg [SETS-1:0] lru;

    reg [DATA_WIDTH-1:0] data0_q, data1_q;
    reg [TW-1:0]         tag0_q, tag1_q, tag_q;
    reg                  look_q;
    reg [ADDR_WIDTH-1:0] addr_q;
    reg                  byp_q;
    reg [DATA_WIDTH-1:0] byp_data_q;

    reg [TW-1:0]         ptag0_q, ptag1_q, ptag_q;
    reg                  plook_q;

    wire hit0 = look_q && (tag0_q == tag_q);
    wire hit1 = (WAYS == 2) && look_q && (tag1_q == tag_q);

    reg fill_active;
    reg fill_way;
    reg fill_kill;

    wire fill_start = fill_wen && !fill_active;
    wire lru_hit_now = (WAYS == 2) && !byp_q && (hit0 || hit1) &&
                       (addr_q[2+WB +: SB] == set_wr);
    wire victim     = (WAYS == 1) ? 1'b0 : (lru_hit_now ? hit0 : lru[set_wr]);
    wire cur_way    = fill_start ? victim : fill_way;
    wire kill_now   = invalidate || (fill_kill && !fill_start);
    wire install    = fill_wen && fill_last && !kill_now;

    reg          walk_active;
    reg [SB-1:0] walk_idx;
    wire         fill_tag_wr = fill_start || install;
    wire         walk_wr     = walk_active && !fill_tag_wr;
    wire         tw0_en      = (fill_tag_wr && cur_way == 1'b0) || walk_wr;
    wire         tw1_en      = (fill_tag_wr && cur_way == 1'b1) || walk_wr;
    wire [SB-1:0] tw_idx     = fill_tag_wr ? set_wr : walk_idx;
    wire [TW-1:0] tw_data    = install ? tag_wr : TAG_INV;

    wire no_look = invalidate || walk_active;
    wire look    = !no_look && !(fill_tag_wr && set_wr == set_rd) && (tag_rd != TAG_INV);
    wire plook   = !no_look && !(fill_tag_wr && set_wr == set_pr) && (tag_pr != TAG_INV);

    integer i;
    initial begin
        for (i = 0; i < DEPTH; i = i + 1) begin data0[i] = 0; data1[i] = 0; end
        for (i = 0; i < SETS; i = i + 1) begin
            tag0[i] = TAG_INV; tag1[i] = TAG_INV; ptag0[i] = TAG_INV; ptag1[i] = TAG_INV;
        end
    end

    always @(posedge clk) begin
        if (fill_wen) begin
            if (cur_way == 1'b0) data0[didx_wr] <= fill_data;
            else                 data1[didx_wr] <= fill_data;
        end
        if (tw0_en) begin tag0[tw_idx] <= tw_data; ptag0[tw_idx] <= tw_data; end
        if (tw1_en) begin tag1[tw_idx] <= tw_data; ptag1[tw_idx] <= tw_data; end
        data0_q <= data0[didx_rd];
        data1_q <= data1[didx_rd];
        tag0_q  <= tag0[set_rd];
        tag1_q  <= tag1[set_rd];
        ptag0_q <= ptag0[set_pr];
        ptag1_q <= ptag1[set_pr];
        tag_q   <= tag_rd;
        ptag_q  <= tag_pr;
        addr_q  <= addr_rd;
        byp_data_q <= fill_data;
    end

    always @(posedge clk) begin
        if (!rstn) begin
            lru         <= {SETS{1'b0}};
            fill_active <= 1'b0;
            fill_way    <= 1'b0;
            fill_kill   <= 1'b0;
            look_q      <= 1'b0;
            plook_q     <= 1'b0;
            byp_q       <= 1'b0;
            walk_active <= 1'b1;
            walk_idx    <= {SB{1'b0}};
        end else begin
            look_q   <= look;
            plook_q  <= plook;
            byp_q    <= fill_wen && !kill_now && (fill_addr[ADDR_WIDTH-1:2] == addr_rd[ADDR_WIDTH-1:2]);

            if (WAYS == 2 && !byp_q && (hit0 || hit1))
                lru[addr_q[2+WB +: SB]] <= hit0;

            if (fill_start) begin
                fill_way    <= victim;
                fill_active <= !fill_last;
                fill_kill   <= 1'b0;
            end else if (fill_wen && fill_last) begin
                fill_active <= 1'b0;
            end

            if (install && WAYS == 2) lru[set_wr] <= ~cur_way;

            if (invalidate) begin
                walk_active <= 1'b1;
                walk_idx    <= {SB{1'b0}};
                if ((fill_active || fill_start) && !(fill_wen && fill_last))
                    fill_kill <= 1'b1;
            end else if (walk_wr) begin
                walk_idx <= walk_idx + 1'b1;
                if (walk_idx == SETS-1) walk_active <= 1'b0;
            end
        end
    end

    wire hit_d = byp_q || hit0 || hit1;

    assign data_out   = byp_q ? byp_data_q : (hit1 ? data1_q : data0_q);
    assign addr_rd_d  = addr_q;
    assign cache_hit  = hit_d;
    assign valid      = hit_d;
    assign cache_miss = !hit_d;
    assign probe_hit  = (plook_q && (ptag0_q == ptag_q)) ||
                        ((WAYS == 2) && plook_q && (ptag1_q == ptag_q));

endmodule
