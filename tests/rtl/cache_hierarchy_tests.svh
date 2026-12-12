
function automatic [31:0] enc_i(input [6:0] op, input [2:0] f3, input [4:0] rd, input [4:0] rs1, input integer imm);
    enc_i = {imm[11:0], rs1, f3, rd, op};
endfunction
function automatic [31:0] enc_addi(input [4:0] rd, input [4:0] rs1, input integer imm);
    enc_addi = enc_i(7'h13, 3'b000, rd, rs1, imm);
endfunction
function automatic [31:0] enc_lw(input [4:0] rd, input [4:0] rs1, input integer imm);
    enc_lw = enc_i(7'h03, 3'b010, rd, rs1, imm);
endfunction
function automatic [31:0] enc_load(input [2:0] f3, input [4:0] rd, input [4:0] rs1, input integer imm);
    enc_load = enc_i(7'h03, f3, rd, rs1, imm);
endfunction
function automatic [31:0] enc_store(input [2:0] f3, input [4:0] rs2, input [4:0] rs1, input integer imm);
    enc_store = {imm[11:5], rs2, rs1, f3, imm[4:0], 7'h23};
endfunction
function automatic [31:0] enc_sw(input [4:0] rs2, input [4:0] rs1, input integer imm);
    enc_sw = enc_store(3'b010, rs2, rs1, imm);
endfunction
function automatic [31:0] enc_branch(input [2:0] f3, input [4:0] rs1, input [4:0] rs2, input integer off);
    enc_branch = {off[12], off[10:5], rs2, rs1, f3, off[4:1], off[11], 7'h63};
endfunction
function automatic [31:0] enc_jal(input [4:0] rd, input integer off);
    enc_jal = {off[20], off[10:1], off[11], off[19:12], rd, 7'h6f};
endfunction
function automatic [31:0] enc_lui(input [4:0] rd, input integer imm20);
    enc_lui = {imm20[19:0], rd, 7'h37};
endfunction
function automatic [31:0] enc_csrrs(input [4:0] rd, input [11:0] csr, input [4:0] rs1);
    enc_csrrs = {csr, rs1, 3'b010, rd, 7'h73};
endfunction
function automatic [31:0] enc_csrrw(input [4:0] rd, input [11:0] csr, input [4:0] rs1);
    enc_csrrw = {csr, rs1, 3'b001, rd, 7'h73};
endfunction
function automatic [31:0] enc_add(input [4:0] rd, input [4:0] rs1, input [4:0] rs2);
    enc_add = {7'b0, rs2, rs1, 3'b000, rd, 7'h33};
endfunction
function automatic [31:0] enc_amo(input [4:0] f5, input [4:0] rd, input [4:0] rs1, input [4:0] rs2);
    enc_amo = {f5, 2'b00, rs2, rs1, 3'b010, rd, 7'h2f};
endfunction
function automatic [31:0] enc_jalr(input [4:0] rd, input [4:0] rs1, input integer imm);
    enc_jalr = enc_i(7'h67, 3'b000, rd, rs1, imm);
endfunction
localparam [31:0] ENC_MRET = 32'h30200073;
localparam [31:0] ENC_NOP  = 32'h00000013;

integer ch_ar_line [0:4095];
integer ch_ar_line_burst [0:4095];
integer ch_aw_line [0:4095];
integer ch_ifetch_ar = 0, ch_ifetch_discarded = 0;
integer ch_flush_in_fill = 0, ch_flush_same_line = 0, ch_irq_in_fill = 0;
integer ch_fwd_count = 0, ch_store_hazard = 0, ch_store_fwd = 0;
integer ch_wb_merges = 0, ch_wb_dup = 0;
reg [31:0] ch_wb_watch = 32'hFFFF_FFF0;
integer ch_pf_ar = 0, ch_demand_ar = 0, ch_mmio_ar = 0, ch_traps = 0, ch_demand_waits_pf = 0, ch_pf_vs_data = 0, ch_pf_violation = 0;
integer ch_id_overlap = 0;
reg [27:0] ch_watch_line = 28'hFFFFFFF;
integer ch_i;

task ch_clear_monitors;
    begin
        for (ch_i = 0; ch_i < 4096; ch_i = ch_i + 1) begin
            ch_ar_line[ch_i] = 0; ch_ar_line_burst[ch_i] = 0; ch_aw_line[ch_i] = 0;
        end
        ch_ifetch_ar = 0; ch_ifetch_discarded = 0;
        ch_flush_in_fill = 0; ch_flush_same_line = 0; ch_irq_in_fill = 0;
        ch_fwd_count = 0; ch_store_hazard = 0; ch_store_fwd = 0;
        ch_wb_merges = 0; ch_wb_dup = 0;
        ch_pf_ar = 0; ch_demand_ar = 0; ch_mmio_ar = 0; ch_traps = 0; ch_demand_waits_pf = 0; ch_pf_vs_data = 0; ch_pf_violation = 0;
        ch_id_overlap = 0;
    end
endtask

always @(posedge clk) begin
    if (s_axil_arvalid && s_axil_arready && s_axil_araddr < 32'h0001_0000) begin
        ch_ar_line[s_axil_araddr[15:4]] = ch_ar_line[s_axil_araddr[15:4]] + 1;
        if (s_axil_arlen == 8'd3) ch_ar_line_burst[s_axil_araddr[15:4]] = ch_ar_line_burst[s_axil_araddr[15:4]] + 1;
        if (s_axil_arid == 3'd1 || (s_axil_arid == 3'd0 && uut.fetch_single)) ch_ifetch_ar = ch_ifetch_ar + 1;
    end
    if (s_axil_awvalid && s_axil_awready && s_axil_awaddr < 32'h0001_0000)
        ch_aw_line[s_axil_awaddr[15:4]] = ch_aw_line[s_axil_awaddr[15:4]] + 1;
    if (uut.fetch_done && (uut.fetch_discard || uut.flush))
        ch_ifetch_discarded = ch_ifetch_discarded + 1;
    if (uut.flush && uut.fetch_wait && !uut.fetch_done && uut.fetch_pc[31:4] == ch_watch_line) begin
        ch_flush_in_fill = ch_flush_in_fill + 1;
        if (uut.flush_target[31:4] == ch_watch_line) ch_flush_same_line = ch_flush_same_line + 1;
    end
    if (uut.trap_enter_r && uut.fetch_wait && !uut.fetch_done)
        ch_irq_in_fill = ch_irq_in_fill + 1;
    if (uut.data_cache_cs && uut.load_forward_use && !uut.data_cache_cache_hit)
        ch_fwd_count = ch_fwd_count + 1;
    if (uut.data_cache_cs && uut.store_buffer_hazard)
        ch_store_hazard = ch_store_hazard + 1;
    if (uut.data_cache_cs && uut.store_forward_use)
        ch_store_fwd = ch_store_fwd + 1;
    begin : wb_dup_check
        integer q, nmatch;
        nmatch = 0;
        for (q = 0; q < 8; q = q + 1)
            if (uut.write_buffer_inst.write_buffer_valid[q] &&
                uut.write_buffer_inst.write_buffer_address[q] == ch_wb_watch) nmatch = nmatch + 1;
        if (uut.write_buffer_inst.write_enable && nmatch > 0 &&
            uut.write_buffer_inst.write_back_addr == ch_wb_watch)
            ch_wb_merges = ch_wb_merges + 1;
        nmatch = 0;
        for (q = 0; q < 8; q = q + 1)
            if (uut.write_buffer_inst.write_buffer_valid[q] &&
                uut.write_buffer_inst.write_buffer_address[q] == ch_wb_watch) nmatch = nmatch + 1;
        if (nmatch > 1) ch_wb_dup = ch_wb_dup + 1;
    end
`ifndef NO_IPREFETCH
    if (s_axil_arvalid && s_axil_arready) begin
        if (s_axil_arid == 3'd2) ch_pf_ar = ch_pf_ar + 1;
        if (s_axil_arid == 3'd1) ch_demand_ar = ch_demand_ar + 1;
    end
    if (uut.pf_wait && uut.fetch_demand_miss && uut.fetch_demand_addr[31:4] == uut.pf_line_q[31:4])
        ch_demand_waits_pf = ch_demand_waits_pf + 1;
    if (uut.pf_req && (uut.data_cache_refill_comb || uut.mshr_candidate_miss || uut.lfb_q_req))
        ch_pf_vs_data = ch_pf_vs_data + 1;
    if (uut.pf_grant && ((uut.ex_mem_valid && (uut.ex_mem_is_load || uut.ex_mem_is_store) &&
        !uut.data_cache_cache_hit) || uut.lfb_q_req)) ch_pf_violation = ch_pf_violation + 1;
`endif
    if (s_axil_arvalid && s_axil_arready && s_axil_araddr >= 32'h0400_0000 && s_axil_araddr < 32'h0400_3000)
        ch_mmio_ar = ch_mmio_ar + 1;
    if (uut.trap_enter_r) ch_traps = ch_traps + 1;
    if (|uut.perf_q_out[2:1] && |uut.perf_q_out[7:4]) ch_id_overlap = ch_id_overlap + 1;
end

integer ch_irq_budget = 0, ch_irq_injected = 0, ch_irq_gap = 0;
reg     ch_irq_force = 0;
always @(posedge clk) begin
    if (ch_irq_force) begin
        if (uut.trap_enter_r) begin
            ch_irq_force <= 0; release uut.mtip; ch_irq_gap <= 300;
        end
    end else if (ch_irq_gap > 0) begin
        ch_irq_gap <= ch_irq_gap - 1;
    end else if (ch_irq_injected < ch_irq_budget && uut.fetch_wait && !uut.fetch_done &&
                 uut.PC >= 32'h20 && uut.PC < 32'h7a0) begin
        force uut.mtip = 1'b1; ch_irq_force <= 1; ch_irq_injected <= ch_irq_injected + 1;
    end
end

task ch_fill_nops(input integer words);
    integer k;
    for (k = 0; k < words; k = k + 1) u_axil_ram.mem[k] = ENC_NOP;
endtask

task load_test88_iline_burst_fill;
    integer k;
    begin
        $display("\n--- Loading Test 88: I-line burst fill ---");
        ch_fill_nops(256);
        u_axil_ram.mem[0] = enc_addi(10, 0, 1);
        for (k = 1; k < 8; k = k + 1) u_axil_ram.mem[k] = enc_addi(10, 10, k + 1);
        u_axil_ram.mem[8] = enc_sw(10, 0, 32'h100);
        u_axil_ram.mem[9] = enc_jal(0, 0);
    end
endtask

task load_test89_iline_flush_mid_fill;
    begin
        $display("\n--- Loading Test 89: flush during I-line fill ---");
        ch_fill_nops(256);
        u_axil_ram.mem[0]  = enc_jal(0, 32'h40);
        u_axil_ram.mem[1]  = enc_addi(2, 0, 7);
        u_axil_ram.mem[2]  = enc_sw(2, 0, 32'h104);
        u_axil_ram.mem[3]  = enc_jal(0, 0);
        u_axil_ram.mem[16] = enc_addi(1, 0, 9);
        u_axil_ram.mem[17] = enc_sw(1, 0, 32'h100);
        u_axil_ram.mem[18] = enc_jal(0, 32'h04 - 32'h48);
    end
endtask

task load_test90_iline_flush_same_line;
    begin
        $display("\n--- Loading Test 90: flush into the line being filled ---");
        ch_fill_nops(256);
        u_axil_ram.mem[0] = enc_jal(0, 8);
        u_axil_ram.mem[1] = enc_addi(5, 5, 100);
        u_axil_ram.mem[2] = enc_addi(5, 0, 1);
        u_axil_ram.mem[3] = enc_addi(5, 5, 10);
        u_axil_ram.mem[4] = enc_sw(5, 0, 32'h108);
        u_axil_ram.mem[5] = enc_jal(0, 0);
    end
endtask

task load_test91_iline_irq_mid_fill;
    integer k;
    begin
        $display("\n--- Loading Test 91: interrupt during I-line fill ---");
        for (k = 0; k < 1100; k = k + 1) u_axil_ram.mem[k] = ENC_NOP;
        u_axil_ram.mem[0] = enc_lui(1, 1);
        u_axil_ram.mem[1] = enc_csrrw(0, 12'h305, 1);
        u_axil_ram.mem[2] = enc_addi(6, 0, 32'h80);
        u_axil_ram.mem[3] = enc_csrrs(0, 12'h304, 6);
        u_axil_ram.mem[4] = enc_addi(7, 0, 8);
        u_axil_ram.mem[5] = enc_csrrs(0, 12'h300, 7);
        u_axil_ram.mem[6] = enc_addi(11, 0, 3);
        u_axil_ram.mem[7] = enc_addi(10, 0, 0);
        for (k = 8; k < 32'h7a0/4; k = k + 1) u_axil_ram.mem[k] = enc_addi(10, 10, 1);
        u_axil_ram.mem[32'h7a0/4] = enc_addi(11, 11, -1);
        u_axil_ram.mem[32'h7a4/4] = enc_branch(3'b001, 11, 0, 32'h20 - 32'h7a4);
        u_axil_ram.mem[32'h7a8/4] = enc_lui(9, 2);
        u_axil_ram.mem[32'h7ac/4] = enc_sw(10, 9, 0);
        u_axil_ram.mem[32'h7b0/4] = enc_sw(20, 9, 4);
        u_axil_ram.mem[32'h7b4/4] = enc_jal(0, 0);
        u_axil_ram.mem[32'h1000/4] = enc_addi(20, 20, 1);
        u_axil_ram.mem[32'h1004/4] = ENC_MRET;
    end
endtask

task load_test92_iline_rvc_straddle;
    reg [31:0] addi4;
    begin
        $display("\n--- Loading Test 92: RVC instruction straddling two lines ---");
        ch_fill_nops(256);
        addi4 = enc_addi(12, 12, 4);
        u_axil_ram.mem[0] = enc_addi(12, 0, 0);
        u_axil_ram.mem[1] = enc_addi(12, 12, 1);
        u_axil_ram.mem[2] = enc_addi(12, 12, 2);
        u_axil_ram.mem[3] = {addi4[15:0], 16'h0001};
        u_axil_ram.mem[4] = {16'h0001, addi4[31:16]};
        u_axil_ram.mem[5] = enc_sw(12, 0, 32'h10c);
        u_axil_ram.mem[6] = enc_jal(0, 0);
    end
endtask

task load_test93_dline_spatial;
    integer k;
    begin
        $display("\n--- Loading Test 93: D-line spatial locality ---");
        ch_fill_nops(256);
        u_axil_ram.mem[0] = enc_addi(1, 0, 32'h200);
        for (k = 0; k < 4; k = k + 1) begin
            u_axil_ram.mem[1 + 2*k] = enc_addi(2, 0, k + 1);
            u_axil_ram.mem[2 + 2*k] = enc_sw(2, 1, 4*k);
        end
        for (k = 0; k < 4; k = k + 1) u_axil_ram.mem[9 + k] = enc_lw(3 + k, 1, 4*k);
        u_axil_ram.mem[13] = enc_add(7, 3, 4);
        u_axil_ram.mem[14] = enc_add(7, 7, 5);
        u_axil_ram.mem[15] = enc_add(7, 7, 6);
        u_axil_ram.mem[16] = enc_jal(0, 0);
    end
endtask

localparam [31:0] T94_BASE = 32'h400;
task load_test94_dline_evict_reload;
    integer o, pc, k;
    reg [31:0] L;
    begin
        $display("\n--- Loading Test 94: dirty line evicted and reloaded at every offset ---");
        for (k = 0; k < 256; k = k + 1) u_axil_ram.mem[k] = ENC_NOP;
        for (o = 0; o < 4; o = o + 1) begin
            L = T94_BASE + 16*o;
            for (k = 0; k < 4; k = k + 1) begin
                u_axil_ram.mem[(L >> 2) + k] = 32'hD000_0000 + 16*o + k;
                u_axil_ram.mem[((L + 32'h400) >> 2) + k] = 32'hE000_0000 + k;
                u_axil_ram.mem[((L + 32'h800) >> 2) + k] = 32'hF000_0000 + k;
            end
        end
        pc = 0;
        u_axil_ram.mem[pc] = enc_lui(20, 2); pc = pc + 1;
        for (o = 0; o < 4; o = o + 1) begin
            L = T94_BASE + 16*o;
            u_axil_ram.mem[pc] = enc_addi(1, 0, L);                       pc = pc + 1;
            u_axil_ram.mem[pc] = enc_addi(2, 0, 32'h5A + o);              pc = pc + 1;
            u_axil_ram.mem[pc] = enc_store(3'b000, 2, 1, 4*o + 1);        pc = pc + 1;
            u_axil_ram.mem[pc] = 32'h0ff0000f;                            pc = pc + 1;
            u_axil_ram.mem[pc] = enc_lw(3, 1, 32'h400);                   pc = pc + 1;
            u_axil_ram.mem[pc] = enc_addi(4, 1, 32'h7ff);                 pc = pc + 1;
            u_axil_ram.mem[pc] = enc_lw(3, 4, 1);                         pc = pc + 1;
            u_axil_ram.mem[pc] = 32'h0ff0000f;                            pc = pc + 1;
            u_axil_ram.mem[pc] = enc_lw(5, 1, 4*((o + 1) % 4));           pc = pc + 1;
            u_axil_ram.mem[pc] = enc_load(3'b100, 6, 1, 4*o + 1);         pc = pc + 1;
            u_axil_ram.mem[pc] = enc_sw(5, 20, 8*o);                      pc = pc + 1;
            u_axil_ram.mem[pc] = enc_sw(6, 20, 8*o + 4);                  pc = pc + 1;
        end
        u_axil_ram.mem[pc] = enc_jal(0, 0);
    end
endtask

task load_test95_dline_store_miss_pending;
    integer k;
    begin
        $display("\n--- Loading Test 95: store to a line pending in the write buffer ---");
        ch_fill_nops(256);
        for (k = 0; k < 4; k = k + 1) u_axil_ram.mem[(32'hA00 >> 2) + k] = 32'hA0A0_0000 + k;
        u_axil_ram.mem[0]  = enc_addi(1, 0, 32'h500);
        u_axil_ram.mem[1]  = enc_addi(1, 1, 32'h500);
        u_axil_ram.mem[2]  = enc_addi(2, 0, 111);
        u_axil_ram.mem[3]  = enc_sw(2, 1, 0);
        u_axil_ram.mem[4]  = enc_addi(4, 1, 32'h400);
        u_axil_ram.mem[5]  = enc_lw(3, 4, 0);
        u_axil_ram.mem[6]  = enc_addi(4, 4, 32'h400);
        u_axil_ram.mem[7]  = enc_lw(3, 4, 0);
        u_axil_ram.mem[8]  = enc_addi(2, 0, 222);
        u_axil_ram.mem[9]  = enc_sw(2, 1, 8);
        u_axil_ram.mem[10] = enc_lw(5, 1, 0);
        u_axil_ram.mem[11] = enc_lw(6, 1, 8);
        u_axil_ram.mem[12] = enc_lw(7, 1, 4);
        u_axil_ram.mem[13] = enc_jal(0, 0);
    end
endtask

task load_test96_dline_subword;
    integer b, pc, k;
    begin
        $display("\n--- Loading Test 96: sub-word accesses across a line ---");
        for (k = 0; k < 256; k = k + 1) u_axil_ram.mem[k] = ENC_NOP;
        for (k = 0; k < 4; k = k + 1) u_axil_ram.mem[(32'h600 >> 2) + k] = {8'h80 + 8'(4*k+3), 8'h10 + 8'(4*k+2), 8'h90 + 8'(4*k+1), 8'h20 + 8'(4*k)};
        for (k = 0; k < 8; k = k + 1) u_axil_ram.mem[(32'h700 >> 2) + k] = 32'hFFFF_FFFF;
        pc = 0;
        u_axil_ram.mem[pc] = enc_addi(1, 0, 32'h600); pc = pc + 1;
        u_axil_ram.mem[pc] = enc_lui(2, 3);           pc = pc + 1;
        u_axil_ram.mem[pc] = enc_addi(3, 0, 32'h700); pc = pc + 1;
        for (b = 0; b < 16; b = b + 1) begin
            u_axil_ram.mem[pc] = enc_load(3'b000, 5, 1, b);  pc = pc + 1;
            u_axil_ram.mem[pc] = enc_sw(5, 2, 4*b);          pc = pc + 1;
            u_axil_ram.mem[pc] = enc_load(3'b100, 5, 1, b);  pc = pc + 1;
            u_axil_ram.mem[pc] = enc_sw(5, 2, 32'h40 + 4*b); pc = pc + 1;
        end
        for (b = 0; b < 8; b = b + 1) begin
            u_axil_ram.mem[pc] = enc_load(3'b001, 5, 1, 2*b);  pc = pc + 1;
            u_axil_ram.mem[pc] = enc_sw(5, 2, 32'h80 + 4*b);   pc = pc + 1;
            u_axil_ram.mem[pc] = enc_load(3'b101, 5, 1, 2*b);  pc = pc + 1;
            u_axil_ram.mem[pc] = enc_sw(5, 2, 32'hA0 + 4*b);   pc = pc + 1;
        end
        for (b = 0; b < 16; b = b + 1) begin
            u_axil_ram.mem[pc] = enc_addi(6, 0, 32'h30 + b);   pc = pc + 1;
            u_axil_ram.mem[pc] = enc_store(3'b000, 6, 3, b);   pc = pc + 1;
        end
        for (b = 0; b < 8; b = b + 1) begin
            u_axil_ram.mem[pc] = enc_addi(6, 0, 32'h500 + b);  pc = pc + 1;
            u_axil_ram.mem[pc] = enc_store(3'b001, 6, 3, 16 + 2*b); pc = pc + 1;
        end
        u_axil_ram.mem[pc] = enc_jal(0, 0);
    end
endtask

task load_test97_dline_amo_lrsc;
    begin
        $display("\n--- Loading Test 97: AMO and LR/SC across line misses ---");
        ch_fill_nops(256);
        u_axil_ram.mem[32'h800 >> 2]       = 100;
        u_axil_ram.mem[(32'h800 >> 2) + 1] = 7;
        u_axil_ram.mem[32'hC00 >> 2]       = 9;
        u_axil_ram.mem[0]  = enc_addi(1, 0, 32'h400);
        u_axil_ram.mem[1]  = enc_addi(1, 1, 32'h400);
        u_axil_ram.mem[2]  = enc_addi(6, 0, 5);
        u_axil_ram.mem[3]  = enc_amo(5'b00000, 5, 1, 6);
        u_axil_ram.mem[4]  = enc_addi(8, 1, 4);
        u_axil_ram.mem[5]  = enc_amo(5'b00010, 7, 8, 0);
        u_axil_ram.mem[6]  = enc_addi(10, 0, 42);
        u_axil_ram.mem[7]  = enc_amo(5'b00011, 9, 8, 10);
        u_axil_ram.mem[8]  = enc_addi(11, 1, 32'h400);
        u_axil_ram.mem[9]  = enc_amo(5'b00010, 12, 11, 0);
        u_axil_ram.mem[10] = enc_addi(14, 0, 77);
        u_axil_ram.mem[11] = enc_amo(5'b00011, 13, 11, 14);
        u_axil_ram.mem[12] = enc_jal(0, 0);
    end
endtask

task load_test98_i2way_no_thrash;
    begin
        $display("\n--- Loading Test 98: two-way I-cache, same-set code lines ---");
        ch_fill_nops(300);
        u_axil_ram.mem[0]  = enc_addi(1, 0, 50);
        u_axil_ram.mem[1]  = enc_addi(10, 10, 1);
        u_axil_ram.mem[2]  = enc_jal(0, 32'h400 - 32'h008);
        u_axil_ram.mem[32'h400 >> 2]       = enc_addi(11, 11, 1);
        u_axil_ram.mem[(32'h400 >> 2) + 1] = enc_addi(1, 1, -1);
        u_axil_ram.mem[(32'h400 >> 2) + 2] = enc_branch(3'b001, 1, 0, 32'h004 - 32'h408);
        u_axil_ram.mem[(32'h400 >> 2) + 3] = enc_jal(0, 0);
    end
endtask

task load_test99_ipf_straight_line;
    integer k;
    begin
        $display("\n--- Loading Test 99: next-line prefetch over DIV-bound straight-line code ---");
        ch_fill_nops(300);
        u_axil_ram.mem[0] = enc_addi(10, 0, 1000);
        u_axil_ram.mem[1] = enc_addi(11, 0, 3);
        u_axil_ram.mem[2] = enc_addi(12, 0, 0);
        for (k = 1; k < 17; k = k + 1) begin
            u_axil_ram.mem[4*k]     = {7'b0000001, 5'd11, 5'd10, 3'b101, 5'd13, 7'h33};
            u_axil_ram.mem[4*k + 1] = enc_add(12, 12, 13);
        end
        u_axil_ram.mem[68] = enc_sw(12, 0, 32'h400);
        u_axil_ram.mem[69] = enc_jal(0, 0);
    end
endtask

task load_test100_ipf_ram_end;
    begin
        $display("\n--- Loading Test 100: prefetch at the end of cacheable memory ---");
        ch_fill_nops(300);
        u_axil_ram.mem[0]  = enc_addi(6, 0, 32'h40);
        u_axil_ram.mem[1]  = enc_lui(1, 32'h4000);
        u_axil_ram.mem[2]  = enc_addi(1, 1, -16);
        u_axil_ram.mem[3]  = enc_jalr(0, 1, 0);
        u_axil_ram.mem[16] = enc_addi(7, 0, 55);
        u_axil_ram.mem[17] = enc_sw(7, 0, 32'h104);
        u_axil_ram.mem[18] = enc_jal(0, 0);
        u_axil_ram.mem[32'hFFF0 >> 2]       = enc_addi(5, 0, 77);
        u_axil_ram.mem[(32'hFFF0 >> 2) + 1] = enc_sw(5, 0, 32'h100);
        u_axil_ram.mem[(32'hFFF0 >> 2) + 2] = enc_jalr(0, 6, 0);
        u_axil_ram.mem[(32'hFFF0 >> 2) + 3] = ENC_NOP;
    end
endtask

task load_test101_ipf_data_priority;
    integer k, pc;
    begin
        $display("\n--- Loading Test 101: data misses beat prefetch to the bus ---");
        ch_fill_nops(300);
        for (k = 0; k < 8; k = k + 1) u_axil_ram.mem[(32'h1000 >> 2) + 4*k] = k + 1;
        pc = 0;
        u_axil_ram.mem[pc] = enc_lui(1, 1);   pc = pc + 1;
        u_axil_ram.mem[pc] = enc_addi(8, 0, 0); pc = pc + 1;
        for (k = 0; k < 8; k = k + 1) begin
            u_axil_ram.mem[pc] = enc_lw(5, 1, 16*k); pc = pc + 1;
            u_axil_ram.mem[pc] = enc_add(8, 8, 5);   pc = pc + 1;
            pc = pc + 4;
        end
        u_axil_ram.mem[pc] = enc_sw(8, 0, 32'h108); pc = pc + 1;
        u_axil_ram.mem[pc] = enc_jal(0, 0);
    end
endtask

task load_test102_ipf_catch_up;
    begin
        $display("\n--- Loading Test 102: fetch catches up with an in-flight prefetch ---");
        ch_fill_nops(300);
        u_axil_ram.mem[0] = enc_addi(2, 0, 0);
        u_axil_ram.mem[1] = enc_addi(3, 0, 5);
        u_axil_ram.mem[2] = enc_addi(10, 0, 0);
        u_axil_ram.mem[3] = enc_add(10, 10, 2);
        u_axil_ram.mem[4] = enc_addi(2, 2, 1);
        u_axil_ram.mem[5] = enc_branch(3'b100, 2, 3, -8);
        u_axil_ram.mem[24] = enc_sw(10, 0, 32'h400);
        u_axil_ram.mem[25] = enc_jal(0, 0);
    end
endtask

task load_test103_wb_coalesce;
    integer k, pc;
    begin
        $display("\n--- Loading Test 103: write-buffer coalescing ---");
        ch_fill_nops(300);
        pc = 0;
        u_axil_ram.mem[pc] = enc_addi(1, 0, 32'h500);   pc = pc + 1;
        u_axil_ram.mem[pc] = enc_addi(7, 0, 32'h540);   pc = pc + 1;
        u_axil_ram.mem[pc] = enc_lui(5, 1);             pc = pc + 1;
        u_axil_ram.mem[pc] = enc_addi(5, 5, -32'h700);  pc = pc + 1;
        u_axil_ram.mem[pc] = enc_lui(6, 1);             pc = pc + 1;
        u_axil_ram.mem[pc] = enc_addi(6, 6, -32'h300);  pc = pc + 1;
        for (k = 0; k < 6; k = k + 1) begin
            u_axil_ram.mem[pc] = enc_addi(2, 0, 11 * (k + 1));  pc = pc + 1;
            u_axil_ram.mem[pc] = enc_sw(2, 1, 4 * (k % 4));     pc = pc + 1;
            u_axil_ram.mem[pc] = enc_addi(8, 0, 7 * (k + 1));   pc = pc + 1;
            u_axil_ram.mem[pc] = enc_sw(8, 7, 4 * (k % 4));     pc = pc + 1;
            u_axil_ram.mem[pc] = enc_lw(3, 5, 0);               pc = pc + 1;
            u_axil_ram.mem[pc] = enc_addi(29, 3, 0);           pc = pc + 1;
            u_axil_ram.mem[pc] = enc_lw(3, 6, 0);               pc = pc + 1;
            u_axil_ram.mem[pc] = enc_addi(29, 3, 0);           pc = pc + 1;
            u_axil_ram.mem[pc] = enc_lw(3, 5, 32'h40);          pc = pc + 1;
            u_axil_ram.mem[pc] = enc_addi(29, 3, 0);           pc = pc + 1;
            u_axil_ram.mem[pc] = enc_lw(3, 6, 32'h40);          pc = pc + 1;
            u_axil_ram.mem[pc] = enc_addi(29, 3, 0);           pc = pc + 1;
            u_axil_ram.mem[pc] = enc_lw(4, 1, 4 * (k % 4));     pc = pc + 1;
            u_axil_ram.mem[pc] = enc_lw(9, 7, 4 * (k % 4));     pc = pc + 1;
        end
        u_axil_ram.mem[pc] = enc_jal(0, 0);
    end
endtask

task run_cache_hierarchy_tests;
    begin
        load_test88_iline_burst_fill();
        ch_clear_monitors();
        reset_cpu();
        #20000;
        $display("\n=== Test 88 Results: I-line burst fill ===");
        check_reg(10, 36, "Straight-line code over 3 lines");
        check_mem(32'h100, 36, "Result stored");
        check_int(ch_ar_line[0], 1, "Line 0x00 fetched once");
        check_int(ch_ar_line[1], 1, "Line 0x10 fetched once");
        check_int(ch_ar_line[2], 1, "Line 0x20 fetched once");
        check_int(ch_ar_line_burst[0] + ch_ar_line_burst[1] + ch_ar_line_burst[2], 3, "All three are ARLEN=3 bursts");
        check_int(uut.u_csr_file.mhpmcounter10_r, ch_ifetch_ar - ch_ifetch_discarded,
                  "memory-fetches counts one per I-side transaction");

        load_test89_iline_flush_mid_fill();
        ch_clear_monitors();
        ch_watch_line = 28'h0;
        reset_cpu();
        #20000;
        $display("\n=== Test 89 Results: flush during I-line fill ===");
        check_mem(32'h100, 9, "Jump target block executed");
        check_mem(32'h104, 7, "Rest of line 0x00 executed after the jump back");
        check_int(ch_flush_in_fill > 0, 1, "Scenario: flush while line 0x00 was filling");
        check_int(ch_ar_line[0], 1, "Abandoned line 0x00 kept: fetched once");
        check_int(ch_ar_line[4], 1, "Line 0x40 fetched once");

        load_test90_iline_flush_same_line();
        ch_clear_monitors();
        ch_watch_line = 28'h0;
        reset_cpu();
        #20000;
        $display("\n=== Test 90 Results: flush into the line being filled ===");
        check_mem(32'h108, 11, "Correct result after flush into in-flight line");
        check_int(ch_flush_same_line > 0, 1, "Scenario: flush target inside the in-flight line");
        check_int(ch_ar_line[0], 1, "No second burst for the in-flight line");
        ch_watch_line = 28'hFFFFFFF;

        load_test91_iline_irq_mid_fill();
        ch_clear_monitors();
        ch_irq_injected = 0; ch_irq_budget = 3;
        reset_cpu();
        #400000;
        ch_irq_budget = 0;
        $display("\n=== Test 91 Results: interrupt during I-line fill ===");
        check_int(ch_irq_injected, 3, "Three interrupts injected");
        check_int(ch_irq_in_fill > 0, 1, "Scenario: trap entry while a burst was in flight");
        check_reg(10, 1440, "Loop result intact across interrupts");
        check_reg(20, 3, "Handler ran once per interrupt");
        check_mem(32'h2000, 1440, "Loop result stored");

        load_test92_iline_rvc_straddle();
        ch_clear_monitors();
        force uut.pf_want = 1'b0;
        reset_cpu();
        #20000;
        release uut.pf_want;
        $display("\n=== Test 92 Results: RVC straddle across lines ===");
        check_reg(12, 7, "Straddling 32-bit instruction executed once");
        check_mem(32'h10c, 7, "Result stored");
        check_int(rvc_split_misses > 0, 1, "Cold split fetch exercised (second half in the next line)");

        load_test93_dline_spatial();
        ch_clear_monitors();
        reset_cpu();
        #20000;
        $display("\n=== Test 93 Results: D-line spatial locality ===");
        check_reg(7, 10, "Four words of one line stored and reloaded");
        check_int(ch_ar_line[32'h20], 1, "Line 0x200 read once");
        check_int(ch_ar_line_burst[32'h20], 1, "... as one ARLEN=3 burst");
        check_int(ch_aw_line[32'h20], 0, "Dirty line still cached (no write-back)");

        load_test94_dline_evict_reload();
        ch_clear_monitors();
        reset_cpu();
        #40000;
        $display("\n=== Test 94 Results: dirty line evicted and reloaded ===");
        begin : t94_checks
            integer o;
            for (o = 0; o < 4; o = o + 1) begin
                check_mem(32'h2000 + 8*o, 32'hD000_0000 + 16*o + ((o + 1) % 4), "Other word of the evicted dirty line");
                check_mem(32'h2004 + 8*o, 32'h5A + o, "Stored byte survives eviction and reload");
                check_mem(T94_BASE + 16*o + 4*o,
                          (32'hD000_0000 + 16*o + o) & 32'hFFFF00FF | ((32'h5A + o) << 8), "Final memory word");
            end
            check_int(ch_fwd_count + ch_aw_line[T94_BASE >> 4] > 0, 1, "Scenario: reload served from the write buffer or after write-back");
        end

        force uut.drain_prediction = 1'b0;
        load_test95_dline_store_miss_pending();
        ch_clear_monitors();
        reset_cpu();
        #30000;
        release uut.drain_prediction;
        #10000;
        $display("\n=== Test 95 Results: store to a line pending in the write buffer ===");
        check_reg(5, 111, "Earlier buffered store visible");
        check_reg(6, 222, "New store visible");
        check_reg(7, 32'hA0A0_0001, "Untouched word of the line intact");
        check_int(ch_store_fwd > 0, 1, "Scenario: store missed on a line pending in the buffer");
        check_int(ch_store_hazard, 0, "The store took the buffered line (no drain wait)");
        check_int(ch_ar_line[32'hA0], 1, "Line 0xA00 read from memory once (no refill after the eviction)");
        check_mem(32'hA00, 111, "Final memory word 0");
        check_mem(32'hA08, 222, "Final memory word 2");

        load_test96_dline_subword();
        ch_clear_monitors();
        reset_cpu();
        #60000;
        $display("\n=== Test 96 Results: sub-word accesses across a line ===");
        begin : t96_checks
            integer b;
            reg [7:0] by;
            reg [15:0] hw;
            reg [31:0] w;
            for (b = 0; b < 16; b = b + 1) begin
                w = u_axil_ram.mem[(32'h600 >> 2) + b/4];
                by = w[8*(b%4) +: 8];
                check_mem(32'h3000 + 4*b, {{24{by[7]}}, by}, "LB at every byte offset");
                check_mem(32'h3040 + 4*b, {24'b0, by}, "LBU at every byte offset");
            end
            for (b = 0; b < 8; b = b + 1) begin
                w = u_axil_ram.mem[(32'h600 >> 2) + b/2];
                hw = w[16*(b%2) +: 16];
                check_mem(32'h3080 + 4*b, {{16{hw[15]}}, hw}, "LH at every halfword offset");
                check_mem(32'h30A0 + 4*b, {16'b0, hw}, "LHU at every halfword offset");
            end
            for (b = 0; b < 4; b = b + 1)
                check_mem(32'h700 + 4*b, {8'(32'h33 + 4*b), 8'(32'h32 + 4*b), 8'(32'h31 + 4*b), 8'(32'h30 + 4*b)}, "SB at every byte offset");
            for (b = 0; b < 4; b = b + 1)
                check_mem(32'h710 + 4*b, {16'(32'h501 + 2*b), 16'(32'h500 + 2*b)}, "SH at every halfword offset");
        end

        load_test97_dline_amo_lrsc();
        ch_clear_monitors();
        reset_cpu();
        #20000;
        $display("\n=== Test 97 Results: AMO and LR/SC across line misses ===");
        check_reg(5, 100, "AMOADD returns old value (line miss)");
        check_mem(32'h800, 105, "AMOADD result in memory");
        check_reg(7, 7, "LR on the same line");
        check_reg(9, 0, "SC succeeds");
        check_mem(32'h804, 42, "SC value in memory");
        check_reg(12, 9, "LR on a cold line");
        check_reg(13, 0, "SC after cold LR succeeds");
        check_mem(32'hC00, 77, "SC value in memory (cold line)");

        load_test98_i2way_no_thrash();
        ch_clear_monitors();
        reset_cpu();
        #30000;
        $display("\n=== Test 98 Results: two-way I-cache, same-set code lines ===");
        check_reg(10, 50, "Loop body A ran 50 times");
        check_reg(11, 50, "Loop body B ran 50 times");
        check_int(ch_ar_line[0], 1, "Line 0x000 fetched once (no thrash)");
        check_int(ch_ar_line[32'h40], 1, "Line 0x400 fetched once (no thrash)");

        force uut.drain_prediction = 1'b0;
        load_test103_wb_coalesce();
        ch_clear_monitors();
        ch_wb_watch = 32'h500;
        reset_cpu();
        #40000;
        $display("\n=== Test 103 Results: write-buffer coalescing ===");
        check_reg(4, 66, "Last reload returns the last store");
        check_int(ch_wb_dup, 0, "Never two buffer entries for the same line");
        check_int(ch_wb_merges >= 5, 1, "Scenario: re-evictions arrived while the line was buffered");
        release uut.drain_prediction;
        #10000;
        check_mem(32'h500, 55, "Final word 0");
        check_mem(32'h504, 66, "Final word 1");
        check_mem(32'h508, 33, "Final word 2");
        check_mem(32'h50C, 44, "Final word 3");
        check_reg(9, 42, "Last reload of M returns its last store");
        check_mem(32'h540, 35, "M final word 0");
        check_mem(32'h544, 42, "M final word 1");
        check_mem(32'h548, 21, "M final word 2");
        check_mem(32'h54C, 28, "M final word 3");
        ch_wb_watch = 32'hFFFF_FFF0;

`ifndef NO_IPREFETCH
        load_test99_ipf_straight_line();
        ch_clear_monitors();
        reset_cpu();
        #40000;
        $display("\n=== Test 99 Results: next-line prefetch over DIV-bound code ===");
        check_mem(32'h400, 16 * 333, "DIV-bound straight-line program completed");
        begin : t99_lines
            integer ln, dup;
            dup = 0;
            for (ln = 0; ln <= 32'h11; ln = ln + 1) if (ch_ar_line[ln] != 1) dup = dup + 1;
            check_int(dup, 0, "Every code line fetched exactly once");
        end
        $display("  Test 99: demand fills=%0d prefetch fills=%0d demand-waits-on-prefetch=%0d", ch_demand_ar, ch_pf_ar, ch_demand_waits_pf);
        check_int(ch_demand_ar <= 2, 1, "At most two demand line fills");
        check_int(ch_pf_ar >= 14, 1, "The rest of the lines came from prefetch");

        load_test100_ipf_ram_end();
        ch_clear_monitors();
        reset_cpu();
        #20000;
        $display("\n=== Test 100 Results: prefetch at the end of cacheable memory ===");
        check_mem(32'h100, 77, "Last cacheable line executed");
        check_mem(32'h104, 55, "Returned from the last line");
        check_int(ch_mmio_ar, 0, "No read of the MMIO line after it");
        check_int(ch_traps, 0, "No fetch fault");

        load_test101_ipf_data_priority();
        ch_clear_monitors();
        reset_cpu();
        #30000;
        $display("\n=== Test 101 Results: data misses beat prefetch to the bus ===");
        check_mem(32'h108, 36, "Loads from eight cold lines summed");
        check_int(ch_pf_vs_data > 0, 1, "Scenario: prefetch request and data miss wanted the bus together");
        check_int(ch_pf_violation, 0, "Prefetch never granted while a data access waited");
        check_int(uut.MSHR_EN ? (ch_id_overlap > 0) : 1, 1, "Scenario: an I-side read and a data line read in flight together");

        load_test102_ipf_catch_up();
        ch_clear_monitors();
        reset_cpu();
        #20000;
        $display("\n=== Test 102 Results: fetch catches up with an in-flight prefetch ===");
        check_mem(32'h400, 10, "Loop then straight-line code completed");
        check_int(ch_demand_waits_pf > 0, 1, "Scenario: demand miss waited on the prefetch of its line");
        begin : t102_lines
            integer ln, dup;
            dup = 0;
            for (ln = 0; ln <= 6; ln = ln + 1) if (ch_ar_line[ln] != 1) dup = dup + 1;
            check_int(dup, 0, "Every code line read exactly once (no duplicate prefetch/demand)");
        end
`endif
    end
endtask
