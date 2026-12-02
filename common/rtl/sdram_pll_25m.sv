`timescale 1ns/1ps

// Generates a phase-aligned 25 MHz system clock (0 deg) and 25 MHz SDRAM
// clock (180 deg) from the 50 MHz Tang Primer 25K Dock oscillator using GW5A PLLA.
module sdram_pll_25m (
    input  wire clk_in,
    output wire clk_sys,
    output wire clk_sdram,
    output wire locked
);
`ifdef __ICARUS__
    reg div_clk = 1'b0;
    reg [3:0] lock_count = 4'd0;

    always @(posedge clk_in) begin
        div_clk <= ~div_clk;
        if (lock_count != 4'd15)
            lock_count <= lock_count + 1'b1;
    end

    assign clk_sys = div_clk;
    assign clk_sdram = ~div_clk;
    assign locked = (lock_count == 4'd15);
`else
    wire unused_clkout2;
    wire unused_clkout3;
    wire unused_clkout4;
    wire unused_clkout5;
    wire unused_clkout6;
    wire unused_clkfbout;
    wire [7:0] unused_mdrdo;

    PLLA pll_inst (
        .LOCK(locked),
        .CLKOUT0(clk_sys),
        .CLKOUT1(clk_sdram),
        .CLKOUT2(unused_clkout2),
        .CLKOUT3(unused_clkout3),
        .CLKOUT4(unused_clkout4),
        .CLKOUT5(unused_clkout5),
        .CLKOUT6(unused_clkout6),
        .CLKFBOUT(unused_clkfbout),
        .CLKIN(clk_in),
        .CLKFB(1'b0),
        .RESET(1'b0),
        .PLLPWD(1'b0),
        .RESET_I(1'b0),
        .RESET_O(1'b0),
        .PSSEL(3'b000),
        .PSDIR(1'b0),
        .PSPULSE(1'b0),
        .SSCPOL(1'b0),
        .SSCON(1'b0),
        .SSCMDSEL(7'b0000000),
        .SSCMDSEL_FRAC(3'b000),
        .MDCLK(1'b0),
        .MDOPC(2'b00),
        .MDAINC(1'b0),
        .MDWDI(8'h00),
        .MDRDO(unused_mdrdo)
    );

    // VCO = 50 MHz * 16 = 800 MHz
    // CLKOUT0 = 800 / 32 = 25 MHz, phase = 0 deg
    // CLKOUT1 = 800 / 32 = 25 MHz, phase = (16 / 32) * 360 = 180 deg
    defparam pll_inst.FCLKIN = "50.0";
    defparam pll_inst.IDIV_SEL = 1;
    defparam pll_inst.FBDIV_SEL = 1;
    defparam pll_inst.MDIV_SEL = 16;
    defparam pll_inst.MDIV_FRAC_SEL = 0;
    defparam pll_inst.ODIV0_SEL = 32;
    defparam pll_inst.ODIV0_FRAC_SEL = 0;
    defparam pll_inst.ODIV1_SEL = 32;
    defparam pll_inst.CLKFB_SEL = "INTERNAL";
    defparam pll_inst.CLKOUT0_EN = "TRUE";
    defparam pll_inst.CLKOUT1_EN = "TRUE";
    defparam pll_inst.CLKOUT2_EN = "FALSE";
    defparam pll_inst.CLKOUT3_EN = "FALSE";
    defparam pll_inst.CLKOUT4_EN = "FALSE";
    defparam pll_inst.CLKOUT5_EN = "FALSE";
    defparam pll_inst.CLKOUT6_EN = "FALSE";
    defparam pll_inst.DYN_DPA_EN = "FALSE";
    defparam pll_inst.CLKOUT0_PE_COARSE = 0;
    defparam pll_inst.CLKOUT0_PE_FINE = 0;
    defparam pll_inst.CLKOUT1_PE_COARSE = 16;
    defparam pll_inst.CLKOUT1_PE_FINE = 0;
    defparam pll_inst.DYN_PE0_SEL = "FALSE";
    defparam pll_inst.DYN_PE1_SEL = "FALSE";
`endif
endmodule
