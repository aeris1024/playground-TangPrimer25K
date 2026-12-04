module top #(
    parameter integer STARTUP_FRAMES = 32_768,
    parameter integer TEST_TONE_FRAMES = 12_207,
    parameter integer STEP_FRAMES = 9_766,
    parameter integer DEBOUNCE_CYCLES = 500_000
) (
    input  wire clk,
    input  wire button_s1,
    input  wire button_s2,
    output wire dac_mclk,
    output wire dac_lrck,
    output wire dac_bclk,
    output wire dac_sdata
);
    wire s1_pressed, s2_pressed;
    reg triangle_melody = 1'b0;
    reg bass_enabled = 1'b0;
    wire frame_start;
    wire [23:0] left_sample, right_sample;

    button_press #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) s1 (
        .clk(clk), .button(button_s1), .pressed(s1_pressed)
    );
    button_press #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) s2 (
        .clk(clk), .button(button_s2), .pressed(s2_pressed)
    );

    always @(posedge clk) begin
        if (s1_pressed)
            triangle_melody <= ~triangle_melody;
        if (s2_pressed)
            bass_enabled <= ~bass_enabled;
    end

    tone_sequencer #(
        .STARTUP_FRAMES(STARTUP_FRAMES), .TEST_TONE_FRAMES(TEST_TONE_FRAMES),
        .STEP_FRAMES(STEP_FRAMES)
    ) tone (
        .clk(clk), .frame_start(frame_start), .triangle_melody(triangle_melody),
        .bass_enabled(bass_enabled), .left_sample(left_sample), .right_sample(right_sample)
    );

    i2s_master audio (
        .clk(clk), .mclk(dac_mclk), .bclk(dac_bclk), .lrck(dac_lrck), .sd_out(dac_sdata),
        .sd_in(1'b0), .frame_start(frame_start), .tx_left(left_sample), .tx_right(right_sample),
        .rx_left(), .rx_right()
    );
endmodule
