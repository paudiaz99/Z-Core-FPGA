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
        check_reg(31, 'h6dc, "User/kernel program completes");
        check_reg(8, 0, "kernel cycles excluded before User entry");
        check_reg(9, 0, "kernel instructions excluded before User entry");
        check_reg(18, 0, "initial User misses zero");
        check_reg(19, 0, "kernel cold load excluded");
        check_reg(20, 1, "User cold load counts once");
        check_int(uut.reg_file.reg_r21_q > 0, 1, "User cycles counted");
        check_reg(22, 4, "only four User instructions retired before syscall");
        check_reg(23, 1, "syscall cold load excluded");
        check_reg(24, 3, "total bank includes kernel and User misses");
        check_reg(25, 2, "User cold store counts once after return");
        check_reg(26, 4, "total bank remains independent");
        if (fail_count) $fatal(1, "User counter checks failed: %0d", fail_count);
        $display("USER COUNTER CHECKS PASS (%0d)", pass_count);
        $finish;
    end
