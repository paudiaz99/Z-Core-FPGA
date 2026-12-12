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

module z_core_branch_pred #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 32,
    parameter TABLE_DEPTH = 128,
    parameter GLOBAL_HISTORY_DEPTH = 5
)(
    input clk,
    input rstn,
    input branch_taken,
    input is_branch,
    input is_jump,
    input spec_jump,
    input is_call,
    input is_return,
    input [ADDR_WIDTH-1:0] return_addr_wr,
    input [ADDR_WIDTH-1:0] inst_addr_wr,
    input [ADDR_WIDTH-1:0] branch_target_wr,
    input [ADDR_WIDTH-1:0] inst_addr_rd,
    input [ADDR_WIDTH-1:0] inst_addr_rd_next,
    input [GLOBAL_HISTORY_DEPTH-1:0] ghr_snapshot,

    output wire branch_taken_pred,
    output wire [ADDR_WIDTH-1:0] branch_target_pred,
    output wire [GLOBAL_HISTORY_DEPTH-1:0] ghr_out
);

localparam STRONG_TAKEN = 3, WEAK_TAKEN = 2, WEAK_NOT_TAKEN = 1, STRONG_NOT_TAKEN = 0;
localparam STRONG_GLOBAL_HISTORY = 3, WEAK_GLOBAL_HISTORY = 2, WEAK_LOCAL = 1, STRONG_LOCAL = 0;
localparam BRANCH_TARGET_BUFF_ADDR_WIDTH = $clog2(TABLE_DEPTH);
localparam BRANCH_TABLE_TAG_WIDTH = ADDR_WIDTH - 1 - BRANCH_TARGET_BUFF_ADDR_WIDTH;
localparam BTB_W = (ADDR_WIDTH - 1) + BRANCH_TABLE_TAG_WIDTH + 2;
integer i_btb, i_pht, i_ghr;

reg                            u_taken, u_is_branch, u_is_jump, u_is_return;
reg [ADDR_WIDTH-1:0]           u_inst_addr, u_target;
reg [GLOBAL_HISTORY_DEPTH-1:0] u_ghr;

always @(posedge clk) begin
    if (~rstn) begin
        u_is_branch <= 1'b0;
        u_is_jump   <= 1'b0;
    end else begin
        u_is_branch <= is_branch;
        u_is_jump   <= is_jump;
    end
    u_taken       <= branch_taken;
    u_is_return   <= is_return;
    u_inst_addr   <= inst_addr_wr;
    u_target      <= branch_target_wr;
    u_ghr         <= ghr_snapshot;
end

wire is_branch_or_jump = u_is_branch || u_is_jump;

reg [GLOBAL_HISTORY_DEPTH-1:0] global_history_shift_reg;
reg [1:0] tournament_state [TABLE_DEPTH-1:0];
reg [1:0] branch_history_table [TABLE_DEPTH-1:0];
reg       branch_table_valid [TABLE_DEPTH-1:0];

reg [ADDR_WIDTH-1:0] return_address_stack [0:15];
reg [3:0] ras_sp;
reg [4:0] ras_count;
wire [3:0] ras_top_index = ras_sp - 4'd1;
wire [3:0] ras_next_index = ras_sp - 4'd2;
wire ras_push = is_jump && is_call;
wire ras_pop = is_jump && is_return;
wire fwd_push = spec_jump && is_call;
wire fwd_pop = spec_jump && is_return;

wire ras_prediction_valid = fwd_push || (fwd_pop ? (ras_count > 5'd1) : (ras_count != 0));
wire [ADDR_WIDTH-1:0] ras_prediction_target = fwd_push ? return_addr_wr :
    (fwd_pop ? return_address_stack[ras_next_index] : return_address_stack[ras_top_index]);

always @(posedge clk) begin
    if (~rstn) begin
        ras_sp <= 4'd0;
        ras_count <= 5'd0;
    end else if (ras_push) begin
        if (ras_pop && ras_count != 0) begin
            return_address_stack[ras_top_index] <= return_addr_wr;
        end else begin
            return_address_stack[ras_sp] <= return_addr_wr;
            ras_sp <= ras_sp + 4'd1;
            if (ras_count < 5'd16)
                ras_count <= ras_count + 5'd1;
        end
    end else if (ras_pop && ras_count != 0) begin
        ras_sp <= ras_sp - 4'd1;
        ras_count <= ras_count - 5'd1;
    end
end

wire [BRANCH_TABLE_TAG_WIDTH-1:0] tag_wr = u_inst_addr[ADDR_WIDTH-1:ADDR_WIDTH-BRANCH_TABLE_TAG_WIDTH];
wire [BRANCH_TARGET_BUFF_ADDR_WIDTH-1:0] addr_wr_pc = u_inst_addr[BRANCH_TARGET_BUFF_ADDR_WIDTH:1];

wire [BRANCH_TABLE_TAG_WIDTH-1:0] tag_rd = inst_addr_rd[ADDR_WIDTH-1:ADDR_WIDTH-BRANCH_TABLE_TAG_WIDTH];
wire [BRANCH_TARGET_BUFF_ADDR_WIDTH-1:0] addr_rd_pc = inst_addr_rd[BRANCH_TARGET_BUFF_ADDR_WIDTH:1];
wire [BRANCH_TARGET_BUFF_ADDR_WIDTH-1:0] addr_rd_next = inst_addr_rd_next[BRANCH_TARGET_BUFF_ADDR_WIDTH:1];

wire [BRANCH_TARGET_BUFF_ADDR_WIDTH-1:0] addr_local_wr  = addr_wr_pc;
wire [BRANCH_TARGET_BUFF_ADDR_WIDTH-1:0] addr_global_wr = addr_wr_pc ^ u_ghr;
wire [BRANCH_TARGET_BUFF_ADDR_WIDTH-1:0] addr_rd = tournament_state[addr_rd_pc][1]
                                                ? (addr_rd_pc ^ global_history_shift_reg)
                                                : addr_rd_pc;

wire local_pred  = branch_history_table[addr_local_wr][1];
wire global_pred = branch_history_table[addr_global_wr][1];
wire local_ok    = (local_pred  == u_taken);
wire global_ok   = (global_pred == u_taken);

function [1:0] pht_next;
    input [1:0] state;
    input taken;
    begin
        case (state)
            STRONG_TAKEN:     pht_next = taken ? STRONG_TAKEN     : WEAK_TAKEN;
            WEAK_TAKEN:       pht_next = taken ? STRONG_TAKEN     : WEAK_NOT_TAKEN;
            WEAK_NOT_TAKEN:   pht_next = taken ? WEAK_TAKEN       : STRONG_NOT_TAKEN;
            STRONG_NOT_TAKEN: pht_next = taken ? WEAK_NOT_TAKEN   : STRONG_NOT_TAKEN;
            default:          pht_next = WEAK_NOT_TAKEN;
        endcase
    end
endfunction

function [1:0] tournament_next;
    input [1:0] state;
    input pred_local_ok;
    input pred_global_ok;
    begin
        tournament_next = state;
        if (pred_local_ok != pred_global_ok) begin
            if (pred_global_ok) begin
                case (state)
                    STRONG_LOCAL:          tournament_next = WEAK_LOCAL;
                    WEAK_LOCAL:            tournament_next = WEAK_GLOBAL_HISTORY;
                    WEAK_GLOBAL_HISTORY:   tournament_next = STRONG_GLOBAL_HISTORY;
                    STRONG_GLOBAL_HISTORY: tournament_next = STRONG_GLOBAL_HISTORY;
                    default:               tournament_next = state;
                endcase
            end else begin
                case (state)
                    STRONG_GLOBAL_HISTORY: tournament_next = WEAK_GLOBAL_HISTORY;
                    WEAK_GLOBAL_HISTORY:   tournament_next = WEAK_LOCAL;
                    WEAK_LOCAL:            tournament_next = STRONG_LOCAL;
                    STRONG_LOCAL:          tournament_next = STRONG_LOCAL;
                    default:               tournament_next = state;
                endcase
            end
        end
    end
endfunction

wire [1:0] next_state_local      = pht_next(branch_history_table[addr_local_wr], u_taken);
wire [1:0] next_state_global     = pht_next(branch_history_table[addr_global_wr], u_taken);
wire [1:0] next_state_tournament = tournament_next(tournament_state[addr_wr_pc], local_ok, global_ok);

reg [BTB_W-1:0] btb_ram [0:TABLE_DEPTH-1];
reg [BTB_W-1:0] btb_q;
reg             btb_rdw_q;

initial begin
    for (i_btb = 0; i_btb < TABLE_DEPTH; i_btb = i_btb + 1)
        btb_ram[i_btb] = {BTB_W{1'b0}};
    btb_q = {BTB_W{1'b0}};
end

always @(posedge clk) begin
    if (is_branch_or_jump)
        btb_ram[addr_wr_pc] <= {u_target[ADDR_WIDTH-1:1], tag_wr, u_is_jump, u_is_jump && u_is_return};
    btb_q     <= btb_ram[addr_rd_next];
    btb_rdw_q <= is_branch_or_jump && (addr_wr_pc == addr_rd_next);
end

wire [ADDR_WIDTH-1:0]             btb_target    = {btb_q[BTB_W-1 -: ADDR_WIDTH-1], 1'b0};
wire [BRANCH_TABLE_TAG_WIDTH-1:0] btb_tag       = btb_q[2 +: BRANCH_TABLE_TAG_WIDTH];
wire                              btb_is_jump   = btb_q[1];
wire                              btb_is_return = btb_q[0];

always @(posedge clk) begin
    if (~rstn) begin
        for (i_btb = 0; i_btb < TABLE_DEPTH; i_btb = i_btb + 1)
            branch_table_valid[i_btb] <= 1'b0;
    end else if (is_branch_or_jump) begin
        branch_table_valid[addr_wr_pc] <= 1'b1;
    end
end

always @(posedge clk) begin
    if (~rstn) begin
        global_history_shift_reg <= {GLOBAL_HISTORY_DEPTH{1'b0}};
        for (i_pht = 0; i_pht < TABLE_DEPTH; i_pht = i_pht + 1) begin
            branch_history_table[i_pht] <= 2'b01;
            tournament_state[i_pht]     <= 2'b01;
        end
    end else if (u_is_branch) begin
        global_history_shift_reg[0]          <= u_taken;
        tournament_state[addr_wr_pc]         <= next_state_tournament;
        branch_history_table[addr_local_wr]  <= next_state_local;
        if (addr_global_wr != addr_local_wr)
            branch_history_table[addr_global_wr] <= next_state_global;
        for (i_ghr = 1; i_ghr < GLOBAL_HISTORY_DEPTH; i_ghr = i_ghr + 1)
            global_history_shift_reg[i_ghr] <= global_history_shift_reg[i_ghr-1];
    end
end

wire btb_hit = branch_table_valid[addr_rd_pc] && !btb_rdw_q && (tag_rd == btb_tag);
assign branch_taken_pred = btb_hit
                        && (btb_is_jump || branch_history_table[addr_rd][1]);
assign branch_target_pred = (btb_hit && btb_is_return && ras_prediction_valid)
                          ? ras_prediction_target : btb_target;
assign ghr_out = global_history_shift_reg;

endmodule
