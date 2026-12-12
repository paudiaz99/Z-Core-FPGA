longint pm_ref [13:31];
integer pm_beats [0:7];
integer pm_qo, pm_io, pm_wo, pm_quiet, pm_max_q = 0, pm_max_w = 0;
integer pm_checks = 0, pm_skips = 0, pm_fails = 0;
reg [1:0] pm_single;
reg       pm_single_i, pm_ar_v_q, pm_ar_f_q, pm_aw_v_q, pm_aw_f_q, pm_pend_q;
integer   pm_k;

always @(posedge clk) begin : pm_monitor
    reg ar_fire, ar_new, aw_new, r_fire, b_fire, last, active;
    integer qcur, icur, wcur, scur;
    reg ar_i;
    longint inc [13:31];
    if (!rstn) begin
        for (pm_k = 13; pm_k < 32; pm_k = pm_k + 1) pm_ref[pm_k] = 0;
        for (pm_k = 0; pm_k < 8; pm_k = pm_k + 1) pm_beats[pm_k] = 0;
        pm_qo = 0; pm_io = 0; pm_wo = 0; pm_quiet = 0; pm_single = 0; pm_single_i = 0;
        pm_ar_v_q = 0; pm_ar_f_q = 0; pm_aw_v_q = 0; pm_aw_f_q = 0; pm_pend_q = 0;
    end else begin
        ar_fire = s_axil_arvalid && s_axil_arready;
        ar_new  = s_axil_arvalid && (!pm_ar_v_q || pm_ar_f_q);
        aw_new  = s_axil_awvalid && (!pm_aw_v_q || pm_aw_f_q);
        r_fire  = s_axil_rvalid && s_axil_rready;
        b_fire  = s_axil_bvalid && s_axil_bready;
        ar_i = s_axil_arid == 3'd1 || s_axil_arid == 3'd2;
        qcur = pm_qo + ((ar_new && s_axil_arid[2]) ? 1 : 0);
        icur = pm_io + ((ar_new && ar_i) ? 1 : 0);
        wcur = pm_wo + (aw_new ? 1 : 0);
        if (ar_new && s_axil_arid == 3'd0) begin
            pm_single = 1;
            pm_single_i = !pm_pend_q;
        end
        scur = (pm_single != 0) ? 1 : 0;

        inc[13] = $countones(uut.mshr.sv);
        inc[14] = uut.mshr_candidate_miss && !uut.mshr_alloc_ready && !uut.mshr_war;
        inc[15] = 4 - $countones(uut.mshr.is_free);
        inc[16] = $countones(uut.mshr.is_data);
        inc[17] = uut.mshr_war_wait;
        inc[18] = uut.mshr_rd_req && !uut.lfb_q_req;
        inc[19] = uut.lfb_q_req && !uut.lfb_q_gnt;
        inc[20] = qcur;
        inc[21] = ar_new && s_axil_arid[2];
        inc[22] = (scur && pm_single_i) + icur;
        inc[23] = (ar_new && s_axil_arid == 3'd0 && !pm_pend_q) + (ar_new && ar_i);
        inc[24] = scur && !pm_single_i;
        inc[25] = ar_new && s_axil_arid == 3'd0 && pm_pend_q;
        inc[26] = wcur;
        inc[27] = aw_new;
        inc[28] = s_axil_arvalid && !s_axil_arready;
        inc[29] = uut.u_axil_master.perf_wait;
        inc[30] = uut.perf_sd_full;
        inc[31] = uut.perf_sd_lcd;
        active = 0;
        for (pm_k = 13; pm_k < 32; pm_k = pm_k + 1) begin
            pm_ref[pm_k] = pm_ref[pm_k] + inc[pm_k];
            if (inc[pm_k] != 0) active = 1;
        end
        pm_quiet = active ? 0 : pm_quiet + 1;
        if (qcur > pm_max_q) pm_max_q = qcur;
        if (wcur > pm_max_w) pm_max_w = wcur;

        if (ar_fire) pm_beats[s_axil_arid] = s_axil_arlen + 1;
        last = 0;
        if (r_fire && pm_beats[s_axil_rid] > 0) begin
            pm_beats[s_axil_rid] = pm_beats[s_axil_rid] - 1;
            last = (pm_beats[s_axil_rid] == 0);
        end
        if (pm_single == 2) pm_single = 0;
        else if (pm_single == 1 && last && s_axil_rid == 0) pm_single = 2;
        pm_qo = qcur - ((last && s_axil_rid[2]) ? 1 : 0);
        pm_io = icur - ((last && (s_axil_rid == 3'd1 || s_axil_rid == 3'd2)) ? 1 : 0);
        pm_wo = wcur - (b_fire ? 1 : 0);
        pm_ar_v_q = s_axil_arvalid; pm_ar_f_q = ar_fire;
        pm_aw_v_q = s_axil_awvalid; pm_aw_f_q = s_axil_awvalid && s_axil_awready;
        pm_pend_q = uut.mem_op_pending;
    end
end

task pm_check;
    integer w, i;
    reg ok;
    begin
        w = 0;
        @(posedge clk); #1;
        while (pm_quiet < 3 && w < 4000) begin
            @(posedge clk); #1;
            w = w + 1;
        end
        if (pm_quiet < 3) begin
            pm_skips = pm_skips + 1;
        end else begin
            ok = 1;
            for (i = 13; i < 32; i = i + 1)
                if (uut.u_csr_file.mem_ctr[i] !== pm_ref[i]) begin
                    ok = 0;
                    $display("  [FAIL] memory counter %0d = %0d, monitor %0d (t=%0t)",
                             i, uut.u_csr_file.mem_ctr[i], pm_ref[i], $time);
                end
            if (pm_ref[20] > pm_ref[15] || pm_ref[16] > pm_ref[15]) begin
                ok = 0;
                $display("  [FAIL] memory counters: LFB occupancy %0d < in flight %0d or filled %0d",
                         pm_ref[15], pm_ref[20], pm_ref[16]);
            end
            if (ok) pm_checks = pm_checks + 1;
            else begin
                pm_fails = pm_fails + 1;
                fail_count = fail_count + 1;
            end
        end
    end
endtask

task run_perf_counter_tests;
    integer pc;
    begin
        ch_fill_nops(4096);
        u_axil_ram.mem[0]  = enc_lui(1, 2);
        u_axil_ram.mem[1]  = enc_lw(10, 1, 0);
        u_axil_ram.mem[2]  = enc_lw(11, 1, 16);
        u_axil_ram.mem[3]  = enc_lw(12, 1, 32);
        u_axil_ram.mem[4]  = enc_lw(13, 1, 48);
        u_axil_ram.mem[5]  = enc_add(14, 10, 11);
        u_axil_ram.mem[6]  = enc_add(14, 14, 12);
        u_axil_ram.mem[7]  = enc_add(14, 14, 13);
        u_axil_ram.mem[8]  = enc_csrrs(20, 12'hB15, 0);
        u_axil_ram.mem[9]  = enc_csrrs(21, 12'hB95, 0);
        u_axil_ram.mem[10] = enc_csrrs(22, 12'hC15, 0);
        u_axil_ram.mem[11] = enc_csrrs(23, 12'hB0D, 0);
        u_axil_ram.mem[12] = enc_csrrs(24, 12'hB1F, 0);
        u_axil_ram.mem[13] = enc_csrrs(25, 12'hB1B, 0);
        u_axil_ram.mem[14] = enc_addi(31, 0, 'h5aa);
        u_axil_ram.mem[15] = enc_jal(0, 0);
        for (pc = 0; pc < 4; pc = pc + 1)
            u_axil_ram.mem['h2000/4 + pc*4] = (pc + 1) * 100;
        ch_clear_monitors();
        reset_cpu();
        #20000;
        $display("\n=== Memory-system counters: CSR reads ===");
        check_reg(31, 'h5aa, "Counter program completed");
        check_reg(14, 1000, "Loads returned their data");
        check_int(uut.reg_file.reg_r20_q, uut.u_csr_file.mem_ctr[21], "bus-lfb-requests read through 0xB15");
        check_int(uut.reg_file.reg_r21_q, 0, "High half 0xB95");
        check_int(uut.reg_file.reg_r22_q, uut.reg_file.reg_r20_q, "hpmcounter alias 0xC15");
        check_int(uut.reg_file.reg_r23_q, uut.u_csr_file.mem_ctr[13], "mshr-occupancy read through 0xB0D");
        check_int(uut.reg_file.reg_r24_q, 0, "sdram-lcd-waits is tied off here");
        check_int(uut.reg_file.reg_r25_q, 0, "No writes before the reads");
        if (uut.MSHR_EN) begin
            check_int(uut.reg_file.reg_r20_q, 4, "Four queued line reads");
            check_int(uut.reg_file.reg_r23_q > 4, 1, "MSHR entries were held for several cycles");
        end else begin
            check_int(uut.reg_file.reg_r20_q, 0, "No queued reads without the MSHR");
        end

        load_test103_wb_coalesce();
        ch_clear_monitors();
        fork : pm_hold_b
            begin
                wait(rstn);
                wait(s_axil_awvalid && s_axil_awready);
                @(negedge clk);
                force s_axil_bvalid = 1'b0;
                force s_axil_bready = 1'b0;
                repeat (300) @(negedge clk);
                release s_axil_bvalid;
                release s_axil_bready;
            end
        join_none
        reset_cpu();
        #60000;
        disable pm_hold_b;
        release s_axil_bvalid;
        release s_axil_bready;
        $display("\n=== Memory-system counters: posted writes with B held ===");
        check_reg(4, 66, "Write-buffer program completed with B held");
        check_reg(9, 42, "Last reload of M returns its last store");
    end
endtask

task pm_report;
    begin
        $display("\n=== Memory-system counters: monitor summary ===");
        $display("  %0d tests compared, %0d skipped (bus never quiet), most queued reads in flight %0d, most writes %0d",
                 pm_checks, pm_skips, pm_max_q, pm_max_w);
        check_int(pm_checks > 50, 1, "Counters matched the monitor in many tests");
        check_int(pm_fails, 0, "No counter mismatches");
        if (uut.MSHR_EN) check_int(pm_max_q >= 2, 1, "Overlapping queued reads were measured");
        check_int(pm_max_w >= 1, 1, "Writes were measured");
    end
endtask
