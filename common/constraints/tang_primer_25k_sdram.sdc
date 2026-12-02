create_clock -name clk50m -period 20.000 -waveform {0.000 10.000} [get_ports {clk}]

# PLLA CLKOUT0 drives the 25 MHz system clock at 0 degrees. Reference the
# external interface to CLKOUT1 at the FPGA clock output pin (180 degrees).
create_generated_clock -name sdram_clk_25m -source [get_ports {clk}] -master_clock clk50m -divide_by 2 -phase 180 [get_ports {sdram_clk}]

# Winbond W9825G6KH A04, section 9.5. Budget 1 ns for board delays:
# round-trip clock + DQ for reads, and clock/data skew for writes and commands.
# Read max uses the worst CL3 tAC (5.4 ns); min uses tLZ (0 ns) to also
# cover the start of output drive, with 1 ns of early-arrival margin.
set_input_delay -clock sdram_clk_25m -max 6.400 [get_ports {sdram_dq[*]}]
set_input_delay -clock sdram_clk_25m -min -1.000 [get_ports {sdram_dq[*]}]

# Output max is setup (1.5 ns) plus board skew. Output min is negative
# hold (1.0 ns) minus board skew. CS also budgets 6 ns on the inverted leg.
set_output_delay -clock sdram_clk_25m -max 2.500 [get_ports {sdram_dq[*] sdram_addr[*] sdram_ba[*] sdram_dqm[*] sdram_ras_n sdram_cas_n sdram_we_n}]
set_output_delay -clock sdram_clk_25m -min -2.000 [get_ports {sdram_dq[*] sdram_addr[*] sdram_ba[*] sdram_dqm[*] sdram_ras_n sdram_cas_n sdram_we_n}]
set_output_delay -clock sdram_clk_25m -max 8.500 [get_ports {sdram_cs}]
set_output_delay -clock sdram_clk_25m -min -2.000 [get_ports {sdram_cs}]
