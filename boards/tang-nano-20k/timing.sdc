create_clock -name clk_27 -period 37.037 -waveform {0 18.518} [get_ports {i_clk}]
create_generated_clock -name clk_mem -source [get_ports {i_clk}] -master_clock clk_27 -multiply_by 6 [get_pins {pll_mem/rpll_inst/CLKOUT}]
create_generated_clock -name clk_mem_cap -source [get_ports {i_clk}] -master_clock clk_27 -multiply_by 6 -phase 135 [get_pins {pll_mem/rpll_inst/CLKOUTP}]
create_generated_clock -name clk_video -source [get_ports {i_clk}] -master_clock clk_27 -divide_by 3 [get_pins {pll_mem/rpll_inst/CLKOUTD}]
create_generated_clock -name clk_sys -source [get_ports {i_clk}] -master_clock clk_27 -multiply_by 13 -divide_by 3 [get_pins {pll_sys/rpll_inst/CLKOUT}]
set_clock_uncertainty -from [get_clocks {clk_mem}] -to [get_clocks {clk_mem}] -setup 0.5
set_clock_uncertainty -from [get_clocks {clk_sys}] -to [get_clocks {clk_sys}] -setup 0.5
set_max_delay -from [get_clocks {clk_sys}] -to [get_clocks {clk_mem}] 6.0
set_max_delay -from [get_clocks {clk_mem}] -to [get_clocks {clk_sys}] 6.0
set_max_delay -from [get_clocks {clk_sys}] -to [get_clocks {clk_video}] 6.0
set_max_delay -from [get_clocks {clk_video}] -to [get_clocks {clk_sys}] 6.0
