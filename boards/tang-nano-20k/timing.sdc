create_clock -name clk_27 -period 37.037 -waveform {0 18.518} [get_ports {i_clk}]
create_generated_clock -name clk_sys -source [get_ports {i_clk}] -master_clock clk_27 -multiply_by 6 [get_pins {pll/rpll_inst/CLKOUT}]
create_generated_clock -name clk_cap -source [get_ports {i_clk}] -master_clock clk_27 -multiply_by 6 [get_pins {pll/rpll_inst/CLKOUTP}]
set_clock_uncertainty -from [get_clocks {clk_sys}] -to [get_clocks {clk_sys}] -setup 0.5
