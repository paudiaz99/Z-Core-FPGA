// SPDX-License-Identifier: MIT
// Copyright (c) 2025–2026 Pau Díaz Cuesta

module uart_break_reset #(
    parameter CLK_HZ   = 50_000_000,
    parameter BREAK_US = 5000
)(
    input  wire clk,
    input  wire uart_rx,
    output wire break_rst
);

    localparam integer BREAK_CYCLES = (CLK_HZ / 1_000_000) * BREAK_US;
    localparam integer CNT_W        = $clog2(BREAK_CYCLES + 1);

    reg rx_meta_r, rx_sync_r;
    always @(posedge clk) begin
        rx_meta_r <= uart_rx;
        rx_sync_r <= rx_meta_r;
    end

    reg [CNT_W-1:0] low_cnt_r;
    reg             break_r;

    always @(posedge clk) begin
        if (rx_sync_r) begin
            low_cnt_r <= {CNT_W{1'b0}};
            break_r   <= 1'b0;
        end else if (low_cnt_r == BREAK_CYCLES[CNT_W-1:0]) begin
            break_r   <= 1'b1;
        end else begin
            low_cnt_r <= low_cnt_r + 1'b1;
        end
    end

    assign break_rst = break_r;

endmodule
