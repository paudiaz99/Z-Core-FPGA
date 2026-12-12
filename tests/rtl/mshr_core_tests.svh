integer ms_max = 0, ms_allocs = 0, ms_completions = 0;
integer ms_alu_under_miss = 0, ms_full_wait = 0;
integer ms_max_q = 0;
integer ms_store_wait = 0, ms_store_violation = 0, ms_store_overlap = 0, ms_war_wait = 0;
reg [63:0] ms_retired_marker = 0, ms_misses_marker = 0;
reg [63:0] ms_loads_marker = 0, ms_stores_marker = 0;
reg ms_cache_partition = 0;
integer ms_expected_traps = 0, ms_barrier_wait = 0, ms_barrier_violation = 0;
integer ms_hit_under_miss = 0, ms_trap_violation = 0;
reg [31:0] ms_barrier_ir = 0;
reg ms_irq_test = 0;
reg ms_expect_alu_overlap = 1;
reg ms_wb_case = 0, ms_wb_done = 0;
integer ms_wb_alloc_overlap = 0, ms_wb_read_violation = 0, ms_wb_complete_violation = 0;
always @(posedge clk) begin
    if (!rstn) begin
        ms_max = 0; ms_allocs = 0; ms_completions = 0; ms_max_q = 0;
        ms_alu_under_miss = 0; ms_full_wait = 0;
        ms_store_wait = 0; ms_store_violation = 0; ms_store_overlap = 0; ms_war_wait = 0;
        ms_retired_marker = 0; ms_misses_marker = 0;
        ms_loads_marker = 0; ms_stores_marker = 0; ms_cache_partition = 0;
        ms_barrier_wait = 0; ms_barrier_violation = 0;
        ms_hit_under_miss = 0; ms_trap_violation = 0;
        ms_wb_done = 0; ms_wb_alloc_overlap = 0;
        ms_wb_read_violation = 0; ms_wb_complete_violation = 0;
    end else begin
        if (uut.mshr_count > ms_max) ms_max = uut.mshr_count;
        if (uut.mshr_load_fire) ms_allocs = ms_allocs + 1;
        if (ms_wb_case) begin
            if (s_axil_bvalid && s_axil_bready) ms_wb_done = 1;
            if (uut.mshr_alloc_fire && uut.mem_op_pending && uut.mem_op_is_write_buffer_r)
                ms_wb_alloc_overlap = ms_wb_alloc_overlap + 1;
            if (s_axil_arvalid && s_axil_arready && s_axil_araddr == 'h2000 && !ms_wb_done)
                ms_wb_read_violation = ms_wb_read_violation + 1;
            if (uut.mshr_complete_fire && !ms_wb_done)
                ms_wb_complete_violation = ms_wb_complete_violation + 1;
        end
        if (uut.mshr_complete_fire) ms_completions = ms_completions + 1;
        if (uut.id_ex_valid && uut.id_ex_ir == ms_barrier_ir && uut.mshr_count != 0) begin
            ms_barrier_wait = ms_barrier_wait + 1;
            if (uut.ex_commit) ms_barrier_violation = ms_barrier_violation + 1;
        end
        if (uut.if_id_valid && uut.if_id_ir == ms_barrier_ir &&
            uut.dec_is_fence && uut.mshr_count != 0)
            ms_barrier_wait = ms_barrier_wait + 1;
        if (uut.u_axil_master.q_cnt > ms_max_q)
            ms_max_q = uut.u_axil_master.q_cnt;
        if (uut.trap_enter_r && uut.mshr_count != 0)
            ms_trap_violation = ms_trap_violation + 1;
        if (uut.mem_wb_valid && uut.mem_wb_reg_write && uut.mem_wb_rd == 23 &&
            uut.u_axil_master.q_cnt != 0)
            ms_hit_under_miss = ms_hit_under_miss + 1;
        if (uut.ex_commit && uut.id_ex_ir == enc_addi(20, 20, 1) &&
            uut.u_axil_master.q_cnt != 0)
            ms_alu_under_miss = ms_alu_under_miss + 1;
        if (uut.mshr_count == 4 && uut.ex_mem_valid && uut.ex_mem_is_load &&
            !uut.data_cache_cache_hit && !uut.mshr_alloc_ready)
            ms_full_wait = ms_full_wait + 1;
        if (uut.id_ex_valid && uut.id_ex_is_store && uut.mshr_count != 0)
            ms_store_wait = ms_store_wait + 1;
        if (uut.mshr_store_fire && uut.mshr.match_any && uut.mshr.has_loads[uut.mshr.match_e])
            ms_store_violation = ms_store_violation + 1;
        if (uut.mshr_count != 0 && uut.ex_mem_valid && uut.ex_mem_is_store &&
            (uut.mshr_store_fire || uut.data_cache_hit_comb))
            ms_store_overlap = ms_store_overlap + 1;
        if (uut.mshr_war) ms_war_wait = ms_war_wait + 1;
        if (uut.mem_wb_valid && uut.mem_wb_reg_write && uut.mem_wb_rd == 31 &&
            uut.mem_wb_fwd_result == 'h5aa) begin
            #1;
            ms_retired_marker = uut.u_csr_file.minstret_r;
            ms_misses_marker = uut.u_csr_file.mhpmcounter12_r;
            ms_loads_marker = uut.u_csr_file.mhpmcounter5_r;
            ms_stores_marker = uut.u_csr_file.mhpmcounter6_r;
            ms_cache_partition = (uut.u_csr_file.mhpmcounter3_r + uut.u_csr_file.mhpmcounter9_r ==
                                  uut.u_csr_file.minstret_r);
        end
    end
end

task ms_load_program(input integer loads, input integer stride, input integer waw);
    integer pc, k;
    begin
        ch_fill_nops(4096);
        ms_expected_traps = 0; ms_barrier_ir = 0; ms_irq_test = 0;
        ms_expect_alu_overlap = 1;
        ms_wb_case = 0;
        u_axil_ram.mem[0] = enc_lui(1, 2);
        u_axil_ram.mem[1] = enc_addi(2, 0, 0);
        u_axil_ram.mem[2] = enc_addi(20, 0, 0);
        u_axil_ram.mem[3] = enc_jal(5, 'h80-12);
        u_axil_ram.mem[4] = enc_addi(2, 0, 1);
        u_axil_ram.mem[5] = enc_jal(5, 'h80-20);
        u_axil_ram.mem[6] = enc_sw(waw ? 10 : 21, 0, 'h400);
        u_axil_ram.mem[7] = enc_addi(31, 0, 'h5aa);
        u_axil_ram.mem[8] = enc_jal(0, 0);
        pc = 'h80/4;
        for (k = 0; k < loads; k = k + 1) begin
            u_axil_ram.mem[pc] = enc_branch(0, 2, 0, 8); pc = pc + 1;
            u_axil_ram.mem[pc] = enc_lw(10+k, 1, k*stride); pc = pc + 1;
            u_axil_ram.mem[pc] = enc_addi(20, 20, 1); pc = pc + 1;
            u_axil_ram.mem['h2000/4+k*stride/4] = (k+1)*10;
        end
        if (waw) begin
            u_axil_ram.mem[pc] = enc_addi(10, 0, 99); pc = pc + 1;
            for (k = 0; k < 12; k = k + 1) begin
                u_axil_ram.mem[pc] = enc_addi(20, 20, 1); pc = pc + 1;
            end
            u_axil_ram.mem[pc] = enc_addi(11, 10, 1); pc = pc + 1;
        end else begin
            u_axil_ram.mem[pc] = enc_addi(21, 0, 0); pc = pc + 1;
            for (k = 0; k < loads; k = k + 1) begin
                u_axil_ram.mem[pc] = enc_add(21, 21, 10+k); pc = pc + 1;
            end
        end
        u_axil_ram.mem[pc] = enc_jalr(0, 5, 0);
    end
endtask

task ms_run_program;
    begin
        ch_clear_monitors();
        fork : ms_delay_read
            begin
                wait(rstn);
                wait(s_axil_arvalid && s_axil_arready && s_axil_araddr == 'h2000);
                @(negedge clk);
                force s_axil_rvalid = 1'b0;
                force s_axil_rready = 1'b0;
                if (ms_irq_test) force uut.mtip = 1'b1;
                repeat (100) @(negedge clk);
                release s_axil_rvalid;
                release s_axil_rready;
            end
            begin
                if (ms_irq_test) begin
                    wait(rstn);
                    wait(uut.trap_enter_r);
                    release uut.mtip;
                end
            end
        join_none
        reset_cpu();
        #50000;
        disable ms_delay_read;
        release s_axil_rvalid;
        release s_axil_rready;
        release uut.mtip;
        check_reg(31, 'h5aa, "MSHR program completed");
        check_int(ch_traps, ms_expected_traps, "MSHR program trap count");
        if (uut.MSHR_EN && ms_expect_alu_overlap)
            check_int(ms_alu_under_miss > 0, 1, "Independent ALU committed during a pending miss");
        check_int(uut.mshr_empty, 1, "Miss queue drained at program completion");
        check_int(ms_store_violation, 0, "No store merges ahead of an older load of its line");
        check_int(ms_barrier_violation, 0, "Barrier cannot commit ahead of pending loads");
        check_int(ms_trap_violation, 0, "Trap cannot enter ahead of pending loads");
        check_int(ms_cache_partition, 1, "Delayed I-cache hit/miss attributes partition retired instructions");
    end
endtask

task ms_barrier_program(input [31:0] instruction, input integer irq);
    integer pc, k;
    begin
        ms_load_program(1, 16, 0);
        ms_barrier_ir = irq ? 32'hffffffff : instruction;
        ms_expect_alu_overlap = 0;
        ms_irq_test = irq != 0;
        ms_expected_traps = (irq != 0 || instruction == 32'h00000073) ? 1 : 0;
        u_axil_ram.mem[3] = enc_addi(6, 0, 'h100);
        u_axil_ram.mem[4] = enc_csrrw(0, 'h305, 6);
        u_axil_ram.mem[5] = enc_addi(6, 0, 7);
        u_axil_ram.mem[6] = enc_lui(12, 'h04002);
        u_axil_ram.mem[7] = enc_addi(7, 0, 128);
        u_axil_ram.mem[8] = enc_csrrw(0, 'h304, 7);
        u_axil_ram.mem[9] = enc_addi(7, 0, 8);
        u_axil_ram.mem[10] = irq ? enc_csrrw(0, 'h300, 7) : enc_addi(0, 0, 0);
        u_axil_ram.mem[11] = enc_jal(5, 'h80-44);
        u_axil_ram.mem[12] = enc_addi(2, 0, 1);
        u_axil_ram.mem[13] = enc_jal(5, 'h80-52);
        u_axil_ram.mem[14] = enc_sw(21, 0, 'h400);
        u_axil_ram.mem[15] = enc_addi(31, 0, 'h5aa);
        u_axil_ram.mem[16] = enc_jal(0, 0);
        u_axil_ram.mem[35] = enc_branch(0, 2, 0, 16);
        u_axil_ram.mem[36] = instruction;
        u_axil_ram.mem[37] = enc_addi(21, 0, 123);
        u_axil_ram.mem[38] = enc_addi(0, 0, 0);
        u_axil_ram.mem[39] = enc_jalr(0, 5, 0);
        u_axil_ram.mem[64] = enc_csrrs(11, 'h342, 0);
        u_axil_ram.mem[65] = enc_csrrs(13, 'h341, 0);
        u_axil_ram.mem[66] = irq ? enc_addi(13, 13, 0) : enc_addi(13, 13, 4);
        u_axil_ram.mem[67] = enc_csrrw(0, 'h341, 13);
        u_axil_ram.mem[68] = 32'h30200073;
        if (irq) begin
            pc = 32;
            for (k = 0; k < 4; k = k + 1) begin
                u_axil_ram.mem[pc] = enc_branch(0, 2, 0, 8); pc = pc + 1;
                u_axil_ram.mem[pc] = enc_lw(10+k, 1, k*16); pc = pc + 1;
                u_axil_ram.mem[pc] = enc_addi(20, 20, 1); pc = pc + 1;
                u_axil_ram.mem['h2000/4+k*4] = (k+1)*10;
            end
            u_axil_ram.mem[pc] = enc_addi(21, 0, 0); pc = pc + 1;
            for (k = 0; k < 4; k = k + 1) begin
                u_axil_ram.mem[pc] = enc_add(21, 21, 10+k); pc = pc + 1;
            end
            u_axil_ram.mem[pc] = enc_jalr(0, 5, 0);
            u_axil_ram.mem[64] = enc_csrrs(28, 'h342, 0);
            u_axil_ram.mem[65] = enc_csrrs(29, 'h341, 0);
            u_axil_ram.mem[66] = enc_addi(29, 29, 0);
            u_axil_ram.mem[67] = enc_csrrw(0, 'h341, 29);
        end
    end
endtask

task run_mshr_core_tests;
    integer k;
    begin : ms_runner
        if ($test$plusargs("mshr-counters-only")) begin
            ms_load_program(4, 16, 0); ms_run_program();
            check_int(ms_retired_marker, 40, "Fixed program retires exactly 40 instructions");
            check_int(ms_misses_marker, 5, "Four cold load lines plus one cold store miss");
            check_int(ms_loads_marker, 4, "Each demand load request counted once");
            check_int(ms_stores_marker, 1, "One demand store request counted");
            ms_load_program(5, 16, 0);
            u_axil_ram.mem[46] = enc_sw(20, 0, 'h410);
            ms_run_program();
            check_int(ms_retired_marker, 47, "Full-queue barrier program retires 47 instructions");
            check_int(ms_misses_marker, 7, "Five load lines and two store lines miss once");
            check_int(ms_loads_marker, 5, "Full-queue program counts five loads");
            check_int(ms_stores_marker, 3, "Warm and real barrier stores plus final store counted");
            ms_load_program(4, 16, 0);
            ms_expect_alu_overlap = 0;
            u_axil_ram.mem[49] = enc_lw(23, 1, 'h40);
            u_axil_ram.mem[50] = 32'h0210ca33;
            u_axil_ram.mem[51] = enc_jalr(0, 5, 0);
            ms_run_program();
            check_int(ms_retired_marker, 44, "Cached load followed by DIV retires exactly 44 instructions");
            check_int(ms_misses_marker, 6, "DIV overlap does not duplicate demand misses");
            disable ms_runner;
        end
        $display("\n--- MSHR: four independent load misses ---");
        ms_load_program(4, 16, 0); ms_run_program();
        check_reg(21, 100, "All four delayed load values are consumed");
        check_reg(20, 8, "Independent ALU operations execute once");
        check_int(ms_max, 4, "Four misses are outstanding together");
        if (uut.MSHR_EN)
            check_int(ms_max_q >= 2, 1, "Several line reads are outstanding on the bus together");
        check_int(ms_allocs, 4, "Four loads allocated once");
        check_int(ms_completions, 4, "Four delayed loads retired once");
        check_int(ch_ar_line['h2000/16] + ch_ar_line['h2010/16] +
                  ch_ar_line['h2020/16] + ch_ar_line['h2030/16], 4,
                  "One burst services each distinct missed line");

        $display("\n--- MSHR: fifth load waits for capacity ---");
        ms_load_program(5, 16, 0); ms_run_program();
        check_reg(21, 150, "Fifth load resumes after a queue slot is freed");
        check_int(ms_max, 4, "Fifth miss cannot exceed queue capacity");
        check_int(ms_full_wait > 0, 1, "Full queue held the fifth load");
        check_int(ms_allocs, 5, "Five loads each allocated once");
        check_int(ms_completions, 5, "Five delayed loads each retired once");

        $display("\n--- MSHR: four loads share a line fill ---");
        ms_load_program(4, 4, 0); ms_run_program();
        check_reg(21, 100, "Shared fill supplies every word offset");
        check_int(ch_ar_line['h2000/16], 1, "Merged misses issue one line burst");
        check_int(ms_allocs, 4, "Shared-line loads still track four destinations");
        check_int(ms_completions, 4, "Shared-line loads each retire once");

        $display("\n--- MSHR: younger write supersedes a late load ---");
        ms_load_program(1, 16, 1); ms_run_program();
        check_reg(10, 99, "Late load cannot overwrite a younger ALU result");
        check_reg(11, 100, "Consumer observes the younger register value");
        check_mem('h400, 99, "Store waits for older misses and sees the final value");
        check_int(ms_allocs, 1, "Superseded load allocated once");
        check_int(ms_completions, 1, "Superseded load still retires once");
        check_int(ms_store_wait > 0, 1, "Store reached EX while the old load was pending");

        $display("\n--- MSHR: younger load replaces an older destination ---");
        ms_load_program(4, 16, 0);
        for (k = 0; k < 4; k = k + 1)
            u_axil_ram.mem[33+3*k] = enc_lw(10, 1, k*16);
        u_axil_ram.mem[45] = enc_addi(21, 10, 0);
        u_axil_ram.mem[46] = enc_addi(0, 0, 0);
        u_axil_ram.mem[47] = enc_addi(0, 0, 0);
        u_axil_ram.mem[48] = enc_addi(0, 0, 0);
        ms_run_program();
        check_reg(10, 40, "Youngest load owns a repeatedly allocated register");
        check_reg(21, 40, "Consumer waits for the youngest load");
        check_int(ms_allocs, 4, "Four WAW loads allocated");
        check_int(ms_completions, 4, "Four WAW loads retired");

        $display("\n--- MSHR: byte and halfword formatting from a merged line ---");
        ms_load_program(4, 4, 0);
        u_axil_ram.mem['h2000/4] = 32'h80ff017f;
        u_axil_ram.mem[33] = enc_load(0, 10, 1, 3);
        u_axil_ram.mem[36] = enc_load(4, 11, 1, 3);
        u_axil_ram.mem[39] = enc_load(1, 12, 1, 2);
        u_axil_ram.mem[42] = enc_load(5, 13, 1, 2);
        ms_run_program();
        check_reg(10, 32'hffffff80, "Deferred LB sign extends");
        check_reg(11, 128, "Deferred LBU zero extends");
        check_reg(12, 32'hffff80ff, "Deferred LH sign extends");
        check_reg(13, 32'h80ff, "Deferred LHU zero extends");
        check_reg(21, 510, "Subword destinations feed dependent arithmetic");
        check_int(ch_ar_line['h2000/16], 1, "Subword misses share one fill");

        $display("\n--- MSHR: cache hit completes under another line miss ---");
        ms_load_program(1, 16, 0);
        ms_expect_alu_overlap = 0;
        u_axil_ram.mem['h2100/4] = 77;
        u_axil_ram.mem[35] = enc_lw(23, 1, 'h100);
        u_axil_ram.mem[36] = enc_addi(21, 0, 0);
        u_axil_ram.mem[37] = enc_add(21, 21, 10);
        u_axil_ram.mem[38] = enc_jalr(0, 5, 0);
        ms_run_program();
        check_reg(23, 77, "Cached load preserves its value under a miss");
        check_int(ms_hit_under_miss > 0, 1, "Cached load writes back before the delayed miss");

        $display("\n--- MSHR: branch and JALR wait for a loaded target ---");
        ms_load_program(1, 16, 0);
        ms_expect_alu_overlap = 0;
        u_axil_ram.mem['h2000/4] = 'h100;
        u_axil_ram.mem[35] = enc_branch(0, 2, 0, 20);
        u_axil_ram.mem[36] = enc_branch(1, 10, 0, 8);
        u_axil_ram.mem[37] = 0;
        u_axil_ram.mem[38] = enc_jalr(0, 10, 0);
        u_axil_ram.mem[39] = 0;
        u_axil_ram.mem[40] = enc_jalr(0, 5, 0);
        u_axil_ram.mem[64] = enc_addi(21, 0, 123);
        u_axil_ram.mem[65] = enc_jalr(0, 5, 0);
        ms_run_program();
        check_reg(21, 123, "Loaded branch operand and JALR target are observed");

        $display("\n--- MSHR: CSR waits for older loads ---");
        ms_barrier_program(enc_csrrs(11, 'hb02, 0), 0); ms_run_program();
        check_int(ms_barrier_wait > 0, 1, "CSR was held while the load was outstanding");
        check_reg(21, 123, "Execution resumes after the CSR barrier");

        $display("\n--- MSHR: LR stays on the atomic path ---");
        ms_barrier_program(enc_amo(2, 11, 1, 0), 0); ms_run_program();
        check_int(ms_barrier_wait > 0, 1, "LR waited for the older deferred load");
        check_int(ms_allocs, 1, "LR was not allocated as a deferred plain load");
        check_reg(11, 10, "LR reads the filled value");

        $display("\n--- MSHR: AMO waits for older loads ---");
        ms_barrier_program(enc_amo(0, 11, 1, 6), 0); ms_run_program();
        check_int(ms_barrier_wait > 0, 1, "AMO waited for the older deferred load");
        check_reg(11, 10, "AMO returns the old value");
        check_mem('h2000, 17, "AMO updates the line after the load");

        $display("\n--- MSHR: uncached access waits for older loads ---");
        ms_barrier_program(enc_lw(11, 12, 0), 0); ms_run_program();
        check_int(ms_barrier_wait > 0, 1, "Uncached read waited for the older deferred load");
        check_int(ms_allocs, 1, "Uncached load was not allocated in the miss queue");

        $display("\n--- MSHR: ECALL drains before trap entry ---");
        ms_barrier_program(32'h00000073, 0); ms_run_program();
        check_int(ms_barrier_wait > 0, 1, "ECALL waited while the load was outstanding");
        check_reg(11, 11, "ECALL records machine-mode cause");
        check_reg(10, 10, "Trap sees the completed older load");

        $display("\n--- MSHR: FENCE waits for outstanding load retirement ---");
        ms_barrier_program(32'h0ff0000f, 0); ms_run_program();
        check_int(ms_barrier_wait > 0, 1, "FENCE was held behind the deferred load");
        check_reg(21, 123, "Execution resumes after FENCE");

        $display("\n--- MSHR: FENCE.I drains loads before cache maintenance ---");
        ms_barrier_program(32'h0000100f, 0); ms_run_program();
        check_int(ms_barrier_wait > 0, 1, "FENCE.I was held behind the deferred load");
        check_reg(10, 10, "Cache maintenance preserves the completed load");
        check_reg(21, 123, "Execution resumes after FENCE.I");

        $display("\n--- MSHR: MRET cannot flush ahead of pending loads ---");
        ms_barrier_program(32'h30200073, 0);
        u_axil_ram.mem[7] = enc_addi(7, 0, 'h100);
        u_axil_ram.mem[8] = enc_csrrw(0, 'h341, 7);
        u_axil_ram.mem[64] = enc_addi(21, 0, 123);
        u_axil_ram.mem[65] = enc_jalr(0, 5, 0);
        ms_run_program();
        check_int(ms_barrier_wait > 0, 1, "MRET was held behind the deferred load");
        check_reg(21, 123, "MRET reaches its target after load completion");

        $display("\n--- MSHR: pending interrupt waits for queue drain ---");
        ms_barrier_program(enc_addi(0, 0, 0), 1); ms_run_program();
        check_reg(28, 32'h80000007, "Timer interrupt taken after deferred loads complete");
        check_int(ms_max, 4, "Interrupt was pending while four loads were outstanding");
        check_reg(10, 10, "Interrupt preserves the completed load");
        check_reg(21, 100, "Interrupt return resumes the exact interrupted calculation");

        $display("\n--- MSHR: a store miss retires under a pending load miss ---");
        ms_load_program(1, 16, 0);
        ms_expect_alu_overlap = 0;
        u_axil_ram.mem['h2400/4] = 5;
        u_axil_ram.mem[35] = enc_addi(23, 0, 77);
        u_axil_ram.mem[36] = enc_branch(0, 2, 0, 8);
        u_axil_ram.mem[37] = enc_sw(23, 1, 'h400);
        u_axil_ram.mem[38] = enc_branch(0, 2, 0, 8);
        u_axil_ram.mem[39] = enc_lw(22, 1, 'h400);
        u_axil_ram.mem[40] = enc_addi(21, 0, 0);
        u_axil_ram.mem[41] = enc_add(21, 21, 10);
        u_axil_ram.mem[42] = enc_add(21, 21, 22);
        u_axil_ram.mem[43] = enc_jalr(0, 5, 0);
        ms_run_program();
        check_reg(22, 77, "Load after the store miss sees the stored word");
        check_reg(21, 87, "Older load and younger load both correct");
        check_mem('h2400, 77, "Store miss reaches the cache line");
        if (uut.MSHR_EN) begin
            check_int(ms_store_overlap > 0, 1, "Store retired while the older load miss was pending");
            check_int(ch_ar_line['h2400/16], 1, "Store-miss line read once");
        end

        $display("\n--- MSHR: a store waits for an older load of its line ---");
        ms_load_program(1, 16, 0);
        ms_expect_alu_overlap = 0;
        u_axil_ram.mem[35] = enc_addi(23, 0, 66);
        u_axil_ram.mem[36] = enc_branch(0, 2, 0, 8);
        u_axil_ram.mem[37] = enc_sw(23, 1, 0);
        u_axil_ram.mem[38] = enc_branch(0, 2, 0, 8);
        u_axil_ram.mem[39] = enc_lw(22, 1, 0);
        u_axil_ram.mem[40] = enc_addi(21, 0, 0);
        u_axil_ram.mem[41] = enc_add(21, 21, 10);
        u_axil_ram.mem[42] = enc_add(21, 21, 22);
        u_axil_ram.mem[43] = enc_jalr(0, 5, 0);
        ms_run_program();
        check_reg(10, 10, "Older load sees the old value");
        check_reg(22, 66, "Younger load sees the store");
        check_reg(21, 76, "Both values consumed");
        check_mem('h2000, 66, "Store reaches memory");
        if (uut.MSHR_EN) check_int(ms_war_wait > 0, 1, "Store waited for the older load of its line");

        $display("\n--- MSHR: uncached store waits for older misses ---");
        ms_barrier_program(enc_sw(6, 12, 'h10), 0); ms_run_program();
        check_int(ms_barrier_wait > 0, 1, "Uncached store was held while the load was outstanding");
        check_int(ms_allocs, 1, "Uncached store was not allocated in the MSHR");

        $display("\n--- MSHR: misaligned store traps only after older misses ---");
        ms_barrier_program(enc_sw(6, 1, 'h401), 0);
        ms_expected_traps = 1;
        ms_run_program();
        check_reg(11, 6, "Store address misaligned cause");
        check_int(ms_barrier_wait > 0, 1, "Misaligned store was held while the load was outstanding");

        $display("\n--- MSHR: load queues behind a write-back of the same line ---");
        ms_load_program(4, 16, 0);
        ms_wb_case = 1;
        ms_expect_alu_overlap = 0;
        force uut.drain_prediction = 1'b1;
        fork : ms_wb_delay
            begin
                wait(rstn);
                wait(uut.ex_commit && uut.id_ex_ir == enc_addi(2, 0, 1));
                @(negedge clk);
                force uut.data_cache_dirty_writeback_enabled = 1'b1;
                force uut.data_cache_dirty_writeback_addr = 32'h2000;
                force uut.data_cache_dirty_writeback_line = {96'b0, 32'd91};
                @(negedge clk);
                release uut.data_cache_dirty_writeback_enabled;
                release uut.data_cache_dirty_writeback_addr;
                release uut.data_cache_dirty_writeback_line;
            end
            begin
                wait(rstn);
                wait(s_axil_awvalid && s_axil_awready && s_axil_awaddr == 'h2000);
                @(negedge clk);
                force s_axil_bvalid = 1'b0;
                force s_axil_bready = 1'b0;
                repeat (100) @(negedge clk);
                release s_axil_bvalid;
                release s_axil_bready;
            end
        join_none
        ms_run_program();
        disable ms_wb_delay;
        release uut.drain_prediction;
        release uut.data_cache_dirty_writeback_enabled;
        release uut.data_cache_dirty_writeback_addr;
        release uut.data_cache_dirty_writeback_line;
        release s_axil_bvalid;
        release s_axil_bready;
        check_int(ms_wb_alloc_overlap > 0, 1, "Load miss allocated while the write-back owned the bus");
        check_int(ms_wb_done, 1, "Delayed write-back response was accepted");
        check_int(ms_wb_read_violation, 0, "Same-line AR waits for the write-back response");
        check_int(ms_wb_complete_violation, 0, "Write response never completes a queued load");
        check_reg(10, 91, "Load sees the newly written-back line");
        check_reg(21, 181, "All four loads retain their correct results");
        ms_wb_case = 0;
    end
endtask
