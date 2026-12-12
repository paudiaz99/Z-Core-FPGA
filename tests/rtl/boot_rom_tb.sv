`timescale 1ns/1ps
module boot_rom_tb;
    reg clk = 0;
    always #10 clk = ~clk;
    reg [1:0] key = 2'b10;
    wire uart_tx;
    z_core_top dut (
        .MAX10_CLK1_50(clk), .ADC_CLK_10(clk), .KEY(key),
        .host_rstn(1'b1), .uart_rx(1'b1), .uart_tx(uart_tx)
    );

    initial begin
        $readmemh("boot-byte0.hex", dut.u_memory.mem0);
        $readmemh("boot-byte1.hex", dut.u_memory.mem1);
        $readmemh("boot-byte2.hex", dut.u_memory.mem2);
        $readmemh("boot-byte3.hex", dut.u_memory.mem3);
        repeat (10) @(negedge clk);
        key[0] = 1;
    end

    string banner = "Z-Core Bootloader";
    reg [7:0] received, expected;
    integer n, bit_index;
    initial begin
        wait (key[0]);
        for (n = 0; n < banner.len() + 2; n = n + 1) begin
            expected = n == 0 ? 8'h0d : n == 1 ? 8'h0a : banner[n-2];
            @(negedge uart_tx);
            #12960;
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                received[bit_index] = uart_tx;
                #8640;
            end
            if (uart_tx !== 1'b1 || received !== expected)
                $fatal(1, "UART byte %0d: expected %02x, got %02x (stop=%b)",
                       n, expected, received, uart_tx);
        end
        $display("BOOT_ROM_OK: real board wrapper emitted bootloader banner");
        $finish;
    end

    initial begin
        #3000000;
        $fatal(1, "TIMEOUT: board wrapper did not emit the bootloader banner");
    end
endmodule
