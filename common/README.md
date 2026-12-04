# Common modules

Reusable RTL, constraints, and simulation helpers belong here only after at
least two designs use them. The SDRAM controller, BIST, pin constraints, and
behavioral model are shared by experiments 006 through 009. Manifest paths may
refer to files below `common/`, but may not escape elsewhere in the repository.

Experiments 010 and 011 share the stereo I2S master, 50 MHz clock constraint,
and DAC testbench monitor.
