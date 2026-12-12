// SPDX-License-Identifier: MIT
module z_core_touch_adc (
    input wire clk, rst, adc_clk_10,
    input wire command_valid,
    input wire [4:0] command_channel,
    output wire command_ready, response_valid,
    output wire [4:0] response_channel,
    output wire [11:0] response_data
);
    wire [4:0] adc_clocks;
    wire locked;
    altpll #(.inclk0_input_frequency(100000),.clk0_multiply_by(1),
        .clk0_divide_by(1),.compensate_clock("CLK0"),
        .intended_device_family("MAX 10"),.operation_mode("NORMAL"),
        .width_clock(5),.port_inclk0("PORT_USED"),.port_inclk1("PORT_UNUSED"),
        .port_areset("PORT_USED"),.port_locked("PORT_USED"),
        .port_clk0("PORT_USED")) pll (
        .inclk({1'b0,adc_clk_10}),.areset(rst),.clk(adc_clocks),.locked(locked)
    );
    zcore_adc_ip adc (
        .clock_clk(clk),.reset_sink_reset_n(!rst),
        .adc_pll_clock_clk(adc_clocks[0]),.adc_pll_locked_export(locked),
        .command_valid(command_valid),.command_channel(command_channel),
        .command_startofpacket(1'b1),.command_endofpacket(1'b1),
        .command_ready(command_ready),.response_valid(response_valid),
        .response_channel(response_channel),.response_data(response_data),
        .response_startofpacket(),.response_endofpacket()
    );
endmodule
