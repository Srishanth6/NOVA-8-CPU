# soc.sdc - Dual-clock timing constraints for nova8_axi_soc_top (SKY130)
#
# Two asynchronous clock domains:
#   aclk : 25.0 ns (40.0 MHz)  - NOVA-8 CPU, AXI4-Lite bridge, 1-to-2 decoder,
#                                Timer peripheral, TX FIFO write, RX FIFO read
#   pclk : 35.0 ns (28.57 MHz) - External TX/RX stream, TX FIFO read, RX FIFO write
#
# CDC choice:
#   aclk and pclk are genuinely asynchronous clock domains. Every signal crossing
#   between them passes through Gray-coded pointers (async_fifo), 2-FF synchronizers
#   (cdc_sync), or async-assert/sync-deassert reset synchronizers (rst_sync) with a
#   4-phase req/ack soft-reset handshake. Declaring set_clock_groups -asynchronous
#   prevents OpenSTA from reporting false cross-domain setup/hold violations while
#   keeping full intra-domain timing analysis on both aclk and pclk across all corners.

current_design nova8_axi_soc_top

create_clock -name aclk -period 25.0000 [get_ports {aclk}]
create_clock -name pclk -period 35.0000 [get_ports {pclk}]

set_clock_groups -asynchronous     -group [get_clocks {aclk}]     -group [get_clocks {pclk}]

set_clock_transition 0.1500 [get_clocks {aclk pclk}]
set_clock_uncertainty 0.2500 [get_clocks {aclk pclk}]

# aclk-domain I/O delays (20% of 25 ns = 5.0 ns)
set_input_delay  5.0000 -clock [get_clocks {aclk}] [get_ports {aresetn}]
set_output_delay 5.0000 -clock [get_clocks {aclk}] [get_ports {irq halted pc_out[*] ram_we ram_addr[*] ram_wdata[*]}]

# pclk-domain I/O delays (20% of 35 ns = 7.0 ns)
set_input_delay  7.0000 -clock [get_clocks {pclk}] [get_ports {presetn tx_ready rx_valid rx_data[*]}]
set_output_delay 7.0000 -clock [get_clocks {pclk}] [get_ports {tx_valid tx_data[*] rx_ready}]

# Environment & design rule constraints (matching SKY130 hd defaults)
set_driving_cell -lib_cell sky130_fd_sc_hd__inv_2 -pin {Y} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [all_inputs]
set_load -pin_load 0.0334 [all_outputs]

set_timing_derate -early 0.9500
set_timing_derate -late  1.0500

set_max_transition  0.7500 [current_design]
set_max_capacitance 0.2000 [current_design]
set_max_fanout      16.0000 [current_design]
