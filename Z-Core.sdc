create_clock -name MAX10_CLK1_50 -period 20.000 [get_ports {MAX10_CLK1_50}]

set_false_path -from [get_ports {uart_rx}]
set_output_delay -clock MAX10_CLK1_50 -max 8.0 [get_ports {uart_tx}]
set_output_delay -clock MAX10_CLK1_50 -min 0.0 [get_ports {uart_tx}]

set_false_path -from [get_ports {gpio_pins[*]}]
set_output_delay -clock MAX10_CLK1_50 -max 8.0 [get_ports {gpio_pins[*]}]
set_output_delay -clock MAX10_CLK1_50 -min 0.0 [get_ports {gpio_pins[*]}]

set_false_path -to [get_ports {LEDR[*]}]

set_false_path -from [get_ports {KEY[*]}]
set_false_path -from [get_ports {host_rstn}]

derive_pll_clocks
create_generated_clock -name sdram_clk_pin \
    -source [get_pins {u_sdram|u_sdram_ctrl|sdram_pll0_inst|altpll_component|auto_generated|pll1|clk[1]}] \
    [get_ports {DRAM_CLK}]
set sdram_out [get_ports {DRAM_ADDR[*] DRAM_BA[*] DRAM_CAS_N DRAM_RAS_N DRAM_WE_N DRAM_CS_N DRAM_CKE DRAM_LDQM DRAM_UDQM DRAM_DQ[*]}]
set_output_delay -clock sdram_clk_pin -max 1.5  $sdram_out
set_output_delay -clock sdram_clk_pin -min -0.8 $sdram_out

set_clock_groups -asynchronous \
    -group [get_clocks {MAX10_CLK1_50}] \
    -group [get_clocks {u_sdram|u_sdram_ctrl|sdram_pll0_inst|altpll_component|auto_generated|pll1|clk[0] u_sdram|u_sdram_ctrl|sdram_pll0_inst|altpll_component|auto_generated|pll1|clk[1] sdram_clk_pin}]

derive_clock_uncertainty
