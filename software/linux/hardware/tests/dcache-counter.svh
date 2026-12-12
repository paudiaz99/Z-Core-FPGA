    reg [4095:0] counter_hex;
    initial begin
        if (!$value$plusargs("counter_hex=%s", counter_hex))
            $fatal(1, "Need +counter_hex=PATH");
        rstn = 0;
        gpio_test_drive = 0;
        gpio_test_en = 0;
        $readmemh(counter_hex, u_axil_ram.mem, 0, 4095);
        reset_cpu();
        wait_cycles(15000);
        check_reg(31, 'h6dc, "counter program completes");
        check_reg(8, 1, "cold load misses once; warm load hits");
        check_reg(9, 2, "cold store misses once; warm store hits");
        check_reg(18, 5, "dirty conflict evictions and reload miss once");
        check_reg(19, 5, "uncached load/store do not miss");
        check_reg(20, 5, "warm access held during divide does not miss");
        check_reg(21, 0, "counter low half rolls over");
        check_reg(22, 'h12345679, "counter high half carries");
        check_reg(23, 0, "read-only low alias matches");
        check_reg(24, 'h12345679, "read-only high alias matches");
        if (fail_count) $fatal(1, "Data-cache counter checks failed: %0d", fail_count);
        $display("DCACHE COUNTER CHECKS PASS (%0d)", pass_count);
        $finish;
    end
