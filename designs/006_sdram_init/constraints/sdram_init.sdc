create_clock -name clk50m -period 20.000 -waveform {0.000 10.000} [get_ports {clk}]
create_generated_clock -name sdram_clk_25m -source [get_ports {clk}] -master_clock clk50m -divide_by 2 -phase 180 [get_ports {sdram_clk}]

# This design only issues initialization and refresh commands. Gowin maps
# the unused DQ inputs away. Use the same output budget as the read/write designs.
set_output_delay -clock sdram_clk_25m -max 2.500 [get_ports {sdram_addr[*] sdram_ba[*] sdram_dqm[*] sdram_ras_n sdram_cas_n sdram_we_n}]
set_output_delay -clock sdram_clk_25m -min -2.000 [get_ports {sdram_addr[*] sdram_ba[*] sdram_dqm[*] sdram_ras_n sdram_cas_n sdram_we_n}]
set_output_delay -clock sdram_clk_25m -max 8.500 [get_ports {sdram_cs}]
set_output_delay -clock sdram_clk_25m -min -2.000 [get_ports {sdram_cs}]
