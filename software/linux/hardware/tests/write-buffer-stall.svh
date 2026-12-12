    // Replay the reachable pipeline state from the real Linux hang:
    // a store misses D-cache behind a full WB, with a mispredicted jump in EX.
    // Seed state once, then let the CPU and AXI RAM run without forced signals.
    initial begin
        rstn = 0;
        gpio_test_drive = 0;
        gpio_test_en = 0;
        // A real load initializes the FPGA cache's registered metadata ports.
        u_axil_ram.mem[0] = 32'h20002083;
        u_axil_ram.mem[1] = 32'h0000006f;
        u_axil_ram.mem['h200/4] = 0;
        u_axil_ram.mem['h24/4] = 32'h0000006f;
        reset_cpu();
        wait_cycles(200);
        @(negedge clk);
        uut.PC = 'h24;
        uut.fetch_wait = 0;
        uut.if_id_valid = 0;
        uut.mem_op_pending = 0;
        uut.wb_issue_valid = 0;
        uut.id_ex_valid = 1;
        uut.id_ex_pc = 4;
        uut.id_ex_imm = 32;
        uut.id_ex_is_jal = 1;
        uut.id_ex_is_jalr = 0;
        uut.id_ex_is_branch = 0;
        uut.id_ex_branch_taken_pred = 0;
        uut.id_ex_branch_target_pred = 0;
        uut.id_ex_rd = 0;
        uut.id_ex_reg_write = 0;
        uut.ex_mem_valid = 1;
        uut.ex_mem_is_store = 1;
        uut.ex_mem_is_load = 0;
        uut.ex_mem_is_amo = 0;
        uut.ex_mem_is_rmw = 0;
        uut.ex_mem_reg_write = 0;
        uut.ex_mem_alu_result = 'h2000;
        uut.ex_mem_rs2_data = 'h1234;
        uut.ex_mem_funct3 = 3'b010;
        uut.data_cache.data_addr_q = 'h2000;
        uut.write_buffer_inst.elem_count = 8;
        uut.write_buffer_inst.read_pointer = 0;
        uut.write_buffer_inst.write_pointer = 0;
        for (integer i=0; i<8; i=i+1) begin
            uut.write_buffer_inst.write_buffer_valid[i] = 1;
            uut.write_buffer_inst.write_buffer_address[i] = 'h4000 + 4*i;
            uut.write_buffer_inst.write_buffer_data[i] = 1+i;
        end
        wait_cycles(2000);
        dump_wb_state("stalled jump");
        $display("stall=%b prediction_flush=%b flush=%b exvalid=%b exstore=%b fetch_wait=%b pending=%b busy=%b ready=%b",
                 uut.ex_stall, uut.prediction_flush, uut.flush, uut.ex_mem_valid, uut.ex_mem_is_store,
                 uut.fetch_wait, uut.mem_op_pending, uut.mem_busy, uut.mem_ready);
        check_ram('h4000, 1, "buffered store drains");
        check_mem('h2000, 'h1234, "blocked store completes");
        check_int(uut.ex_mem_is_store, 0, "pipeline advances");
        check_int(uut.u_csr_file.mhpmcounter12_r, 2, "full-buffer stalled miss counted once");
        if (fail_count) $fatal(1, "Write-buffer liveness checks failed: %0d", fail_count);
        $display("WRITE-BUFFER LIVENESS CHECKS PASS (%0d)", pass_count);
        $finish;
    end
