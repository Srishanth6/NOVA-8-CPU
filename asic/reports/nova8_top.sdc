###############################################################################
# Created by write_sdc
###############################################################################
current_design nova8_top
###############################################################################
# Timing Constraints
###############################################################################
create_clock -name clk -period 20.0000 [get_ports {clk}]
set_clock_transition 0.1500 [get_clocks {clk}]
set_clock_uncertainty 0.2500 clk
set_propagated_clock [get_clocks {clk}]
set_input_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {rst}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {halted}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {pc_out[0]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {pc_out[1]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {pc_out[2]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {pc_out[3]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {pc_out[4]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {pc_out[5]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {pc_out[6]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {pc_out[7]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_addr[0]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_addr[1]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_addr[2]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_addr[3]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_addr[4]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_addr[5]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_addr[6]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_addr[7]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_wdata[0]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_wdata[1]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_wdata[2]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_wdata[3]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_wdata[4]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_wdata[5]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_wdata[6]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_wdata[7]}]
set_output_delay 4.0000 -clock [get_clocks {clk}] -add_delay [get_ports {ram_we}]
###############################################################################
# Environment
###############################################################################
set_load -pin_load 0.0334 [get_ports {halted}]
set_load -pin_load 0.0334 [get_ports {ram_we}]
set_load -pin_load 0.0334 [get_ports {pc_out[7]}]
set_load -pin_load 0.0334 [get_ports {pc_out[6]}]
set_load -pin_load 0.0334 [get_ports {pc_out[5]}]
set_load -pin_load 0.0334 [get_ports {pc_out[4]}]
set_load -pin_load 0.0334 [get_ports {pc_out[3]}]
set_load -pin_load 0.0334 [get_ports {pc_out[2]}]
set_load -pin_load 0.0334 [get_ports {pc_out[1]}]
set_load -pin_load 0.0334 [get_ports {pc_out[0]}]
set_load -pin_load 0.0334 [get_ports {ram_addr[7]}]
set_load -pin_load 0.0334 [get_ports {ram_addr[6]}]
set_load -pin_load 0.0334 [get_ports {ram_addr[5]}]
set_load -pin_load 0.0334 [get_ports {ram_addr[4]}]
set_load -pin_load 0.0334 [get_ports {ram_addr[3]}]
set_load -pin_load 0.0334 [get_ports {ram_addr[2]}]
set_load -pin_load 0.0334 [get_ports {ram_addr[1]}]
set_load -pin_load 0.0334 [get_ports {ram_addr[0]}]
set_load -pin_load 0.0334 [get_ports {ram_wdata[7]}]
set_load -pin_load 0.0334 [get_ports {ram_wdata[6]}]
set_load -pin_load 0.0334 [get_ports {ram_wdata[5]}]
set_load -pin_load 0.0334 [get_ports {ram_wdata[4]}]
set_load -pin_load 0.0334 [get_ports {ram_wdata[3]}]
set_load -pin_load 0.0334 [get_ports {ram_wdata[2]}]
set_load -pin_load 0.0334 [get_ports {ram_wdata[1]}]
set_load -pin_load 0.0334 [get_ports {ram_wdata[0]}]
set_driving_cell -lib_cell sky130_fd_sc_hd__clkinv_2 -pin {Y} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {clk}]
set_driving_cell -lib_cell sky130_fd_sc_hd__inv_2 -pin {Y} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {rst}]
set_timing_derate -early 0.9500
set_timing_derate -late 1.0500
###############################################################################
# Design Rules
###############################################################################
set_max_transition 0.7500 [current_design]
set_max_capacitance 0.2000 [current_design]
set_max_fanout 16.0000 [current_design]
