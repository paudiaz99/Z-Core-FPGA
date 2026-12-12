integer fi_target_prefetches = 0;
integer fi_target_before_fence = 0;
integer fi_completions = 0;
always @(posedge clk) begin
    if (!rstn) begin
        fi_target_prefetches = 0;
        fi_target_before_fence = 0;
        fi_completions = 0;
    end else begin
        if (uut.pf_wait && s_axil_arvalid && s_axil_arready &&
            s_axil_araddr == 32'h400)
            fi_target_prefetches = fi_target_prefetches + 1;
        if (uut.ex_commit && uut.id_ex_pc == 32'h400 && fi_completions == 0)
            fi_target_before_fence = fi_target_before_fence + 1;
        if (uut.fence_i_finish) fi_completions = fi_completions + 1;
    end
end

task load_fencei_line(input integer prefetched_only);
    integer pc;
    begin
        ch_fill_nops(512);
        if (prefetched_only) begin
            u_axil_ram.mem[0] = enc_addi(2, 0, 100);
            u_axil_ram.mem[1] = enc_addi(3, 0, 3);
            u_axil_ram.mem[2] = enc_jal(0, 32'h3f0 - 8);
            u_axil_ram.mem['h3f0/4] = {7'b0000001, 5'd3, 5'd2, 3'b100, 5'd4, 7'h33};
            u_axil_ram.mem['h3f4/4] = enc_jal(0, 32'h80 - 32'h3f4);
        end else begin
            u_axil_ram.mem[0] = enc_jal(5, 32'h400);
            u_axil_ram.mem[1] = enc_jal(0, 32'h80 - 4);
        end
        u_axil_ram.mem['h400/4] = enc_addi(10, 0, 1);
        u_axil_ram.mem['h404/4] = enc_jalr(0, 5, 0);

        pc = 'h80/4;
        u_axil_ram.mem[pc] = enc_addi(11, 10, 0); pc = pc + 1;
        u_axil_ram.mem[pc] = enc_lui(2, 'h00200); pc = pc + 1;
        u_axil_ram.mem[pc] = enc_addi(2, 2, 'h513); pc = pc + 1;
        u_axil_ram.mem[pc] = enc_sw(2, 0, 'h400); pc = pc + 1;
        u_axil_ram.mem[pc] = 32'h0000100f; pc = pc + 1;
        u_axil_ram.mem[pc] = enc_jal(5, 'h400 - pc*4); pc = pc + 1;
        u_axil_ram.mem[pc] = enc_sw(10, 0, 'h500); pc = pc + 1;
        u_axil_ram.mem[pc] = enc_jal(0, 0);
    end
endtask

task run_fpga_fencei_tests;
    integer pf_only;
    begin
        for (pf_only = 0; pf_only < 2; pf_only = pf_only + 1) begin
            $display("\n--- FENCE.I line test: prefetched-only=%0d ---", pf_only);
            load_fencei_line(pf_only);
            ch_clear_monitors();
            reset_cpu();
            #20000;
            check_int(fi_completions, 1, "FENCE.I completes once");
            check_int(fi_target_before_fence, pf_only ? 0 : 1,
                      "Original target execution before FENCE.I");
            if (pf_only)
                check_int(fi_target_prefetches > 0, 1, "Target was installed by prefetch");
            check_reg(11, pf_only ? 0 : 1, "Original code result before replacement");
            check_reg(10, 2, "FENCE.I executes the replacement instruction");
            check_mem('h500, 2, "Replacement code result stored");
            check_ram('h400, enc_addi(10, 0, 2), "Dirty instruction published to RAM");
            check_int(ch_aw_line['h400/16] > 0, 1, "Code line written back during clean");
            check_int(ch_traps, 0, "No traps in self-modifying code");
        end
    end
endtask
