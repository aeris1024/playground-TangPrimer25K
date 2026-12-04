# All FPGA registers use the Dock oscillator. Divided clocks only go to pins.
create_clock -name clk -period 20.000 [get_ports {clk}]
