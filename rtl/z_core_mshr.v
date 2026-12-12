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

module z_core_mshr (
    input  wire         clk, rstn,
    input  wire         alloc_valid,
    input  wire         alloc_store,
    input  wire [31:0]  alloc_addr,
    input  wire [4:0]   alloc_rd,
    input  wire [2:0]   alloc_funct3,
    input  wire         alloc_icache_hit, alloc_user,
    input  wire [31:0]  alloc_wdata,
    input  wire [3:0]   alloc_wstrb,
    output wire         alloc_ready,
    output wire         alloc_war,
    output wire [3:0]   alloc_tag,
    output wire         rd_req,
    output wire [31:0]  rd_addr,
    output wire [1:0]   rd_slot,
    input  wire         rd_gnt,
    input  wire         fill_valid,
    input  wire [1:0]   fill_slot,
    input  wire [1:0]   fill_beat,
    input  wire         fill_last,
    input  wire [31:0]  fill_data,
    output wire         svc_valid,
    output wire [1:0]   svc_pick,
    output wire [31:0]  pick_addr,
    input  wire [1:0]   svc_sel,
    output wire [31:0]  svc_addr,
    output wire [127:0] svc_line,
    output wire         svc_dirty,
    input  wire         svc_done,
    output wire         complete_valid,
    input  wire         complete_ready,
    output wire [3:0]   complete_tag,
    output wire [4:0]   complete_rd,
    output wire [31:0]  complete_value,
    output wire         complete_icache_hit, complete_user,
    output wire         empty,
    output wire [4:0]   loads,
    output wire [2:0]   lines,
    output wire [2:0]   data_wait,
    output wire         cand_wait
);
    localparam FREE = 3'd0, WAIT = 3'd1, BUS = 3'd2, DATA = 3'd3, DONE = 3'd4;

    reg  [2:0]   state [0:3];
    reg  [27:0]  line  [0:3];
    reg  [127:0] data  [0:3];
    reg  [15:0]  smask [0:3];
    reg  [15:0]  sv;
    reg  [4:0]   s_rd  [0:15];
    reg  [2:0]   s_f3  [0:15];
    reg  [3:0]   s_off [0:15];
    reg  [15:0]  s_ich, s_usr;

    function [31:0] load_value;
        input [127:0] ln;
        input [3:0] offset;
        input [2:0] kind;
        reg [31:0] word, shifted;
        begin
            word = ln[offset[3:2]*32 +: 32];
            shifted = word >> (offset[1:0]*8);
            case (kind)
                3'b000: load_value = {{24{shifted[7]}}, shifted[7:0]};
                3'b001: load_value = {{16{shifted[15]}}, shifted[15:0]};
                3'b100: load_value = {24'b0, shifted[7:0]};
                3'b101: load_value = {16'b0, shifted[15:0]};
                default: load_value = word;
            endcase
        end
    endfunction

    reg [3:0] live, is_free, is_wait, is_data, has_data, has_loads, match;
    integer e, s;
    always @* begin
        for (e = 0; e < 4; e = e + 1) begin
            is_free[e]   = state[e] == FREE;
            is_wait[e]   = state[e] == WAIT;
            is_data[e]   = state[e] == DATA;
            live[e]      = state[e] == WAIT || state[e] == BUS || state[e] == DATA;
            has_data[e]  = state[e] == DATA || state[e] == DONE;
            has_loads[e] = |sv[4*e +: 4];
            match[e]     = live[e] && line[e] == alloc_addr[31:4];
        end
    end

    reg       match_any, free_any, slot_any;
    reg [1:0] match_e, free_e, slot_s;
    always @* begin
        match_any = 1'b0; match_e = 2'd0;
        free_any = 1'b0;  free_e = 2'd0;
        for (e = 3; e >= 0; e = e - 1) begin
            if (match[e])   begin match_any = 1'b1; match_e = e[1:0]; end
            if (is_free[e]) begin free_any = 1'b1;  free_e = e[1:0];  end
        end
        slot_any = 1'b0; slot_s = 2'd0;
        for (s = 3; s >= 0; s = s - 1)
            if (!sv[4*match_e + s]) begin slot_any = 1'b1; slot_s = s[1:0]; end
    end
    wire [1:0] tgt_e = match_any ? match_e : free_e;
    wire [1:0] tgt_s = match_any ? slot_s : 2'd0;
    assign alloc_ready = alloc_store ? (match_any ? !has_loads[match_e] : free_any)
                                     : (match_any ? slot_any : free_any);
    assign alloc_war   = alloc_valid && alloc_store && match_any && has_loads[match_e];
    assign alloc_tag   = {tgt_e, tgt_s};
    wire   push        = alloc_valid && alloc_ready;

    reg       cand_v;
    reg [1:0] cand_e;
    reg [3:0] wait_next;
    reg       wn_any;
    reg [1:0] wn_e;
    always @* begin
        wait_next = is_wait;
        if (rd_gnt) wait_next[cand_e] = 1'b0;
        wn_any = 1'b0; wn_e = 2'd0;
        for (e = 3; e >= 0; e = e - 1)
            if (wait_next[e]) begin wn_any = 1'b1; wn_e = e[1:0]; end
    end
    assign rd_req    = cand_v && is_wait[cand_e];
    assign rd_addr   = {line[cand_e], 4'b0000};
    assign rd_slot   = cand_e;
    assign cand_wait = rd_req;

    reg       svc_any;
    reg [1:0] svc_e;
    always @* begin
        svc_any = 1'b0; svc_e = 2'd0;
        for (e = 3; e >= 0; e = e - 1)
            if (is_data[e]) begin svc_any = 1'b1; svc_e = e[1:0]; end
    end
    assign svc_valid = svc_any;
    assign svc_pick  = svc_e;
    assign pick_addr = {line[svc_e], 4'b0000};
    assign svc_addr  = {line[svc_sel], 4'b0000};
    assign svc_line  = data[svc_sel];
    assign svc_dirty = |smask[svc_sel];

    reg       comp_any;
    reg [3:0] comp_i;
    always @* begin
        comp_any = 1'b0; comp_i = 4'd0;
        for (s = 15; s >= 0; s = s - 1)
            if (sv[s] && has_data[s >> 2]) begin comp_any = 1'b1; comp_i = s[3:0]; end
    end
    assign complete_valid      = comp_any;
    assign complete_tag        = comp_i;
    assign complete_rd         = s_rd[comp_i];
    assign complete_value      = load_value(data[comp_i[3:2]], s_off[comp_i], s_f3[comp_i]);
    assign complete_icache_hit = s_ich[comp_i];
    assign complete_user       = s_usr[comp_i];
    wire   pop = comp_any && complete_ready;

    function [4:0] pop16;
        input [15:0] v;
        integer k;
        begin
            pop16 = 5'd0;
            for (k = 0; k < 16; k = k + 1) pop16 = pop16 + {4'd0, v[k]};
        end
    endfunction
    function [2:0] pop4;
        input [3:0] v;
        pop4 = {2'b0, v[0]} + {2'b0, v[1]} + {2'b0, v[2]} + {2'b0, v[3]};
    endfunction
    assign empty     = &is_free;
    assign loads     = pop16(sv);
    assign lines     = pop4(~is_free);
    assign data_wait = pop4(is_data);

    reg [15:0] sv_next;
    integer b;
    always @(posedge clk) begin
        if (!rstn) begin
            for (e = 0; e < 4; e = e + 1) begin
                state[e] <= FREE;
                smask[e] <= 16'b0;
            end
            sv <= 16'b0;
            s_ich <= 16'b0;
            s_usr <= 16'b0;
            cand_v <= 1'b0;
            cand_e <= 2'd0;
        end else begin
            sv_next = sv;
            if (pop) sv_next[comp_i] = 1'b0;
            if (push && !alloc_store) sv_next[{tgt_e, tgt_s}] = 1'b1;
            cand_v <= wn_any;
            cand_e <= wn_e;
            if (rd_gnt) state[cand_e] <= BUS;
            if (fill_valid) begin
                for (b = 0; b < 4; b = b + 1)
                    if (!smask[fill_slot][4*fill_beat + b])
                        data[fill_slot][32*fill_beat + 8*b +: 8] <= fill_data[8*b +: 8];
                if (fill_last) state[fill_slot] <= DATA;
            end
            if (svc_done) state[svc_sel] <= (sv_next[4*svc_sel +: 4] == 4'b0) ? FREE : DONE;
            if (push) begin
                if (!match_any) begin
                    state[tgt_e] <= WAIT;
                    line[tgt_e]  <= alloc_addr[31:4];
                end
                if (alloc_store) begin
                    for (b = 0; b < 4; b = b + 1)
                        if (alloc_wstrb[b])
                            data[tgt_e][32*alloc_addr[3:2] + 8*b +: 8] <= alloc_wdata[8*b +: 8];
                    smask[tgt_e] <= (match_any ? smask[tgt_e] : 16'b0) |
                                    ({12'b0, alloc_wstrb} << (4*alloc_addr[3:2]));
                end else begin
                    if (!match_any) smask[tgt_e] <= 16'b0;
                    s_rd[{tgt_e, tgt_s}]  <= alloc_rd;
                    s_f3[{tgt_e, tgt_s}]  <= alloc_funct3;
                    s_off[{tgt_e, tgt_s}] <= alloc_addr[3:0];
                    s_ich[{tgt_e, tgt_s}] <= alloc_icache_hit;
                    s_usr[{tgt_e, tgt_s}] <= alloc_user;
                end
            end
            sv <= sv_next;
            for (e = 0; e < 4; e = e + 1)
                if (state[e] == DONE && !(svc_done && svc_sel == e) && sv_next[4*e +: 4] == 4'b0)
                    state[e] <= FREE;
        end
    end

endmodule
