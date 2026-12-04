module loopback_bist #(
    parameter integer STARTUP_FRAMES = 32_768,
    parameter integer SETTLE_FRAMES = 512,
    parameter integer MEASURE_FRAMES = 2_048
) (
    input  wire clk,
    input  wire reset,
    input  wire frame_start,
    input  wire signed [23:0] rx_left,
    input  wire signed [23:0] rx_right,
    output wire signed [23:0] tx_left,
    output wire signed [23:0] tx_right,
    output wire pass,
    output wire fail,
    output reg [59:0] left_metrics,
    output reg [59:0] right_metrics
);
    localparam [1:0] STARTUP = 0, SETTLE = 1, MEASURE = 2, FINISHED = 3;
    localparam integer TEST_FRAMES = SETTLE_FRAMES > MEASURE_FRAMES ?
                                    SETTLE_FRAMES : MEASURE_FRAMES;
    localparam integer MAX_FRAMES = STARTUP_FRAMES > TEST_FRAMES ? STARTUP_FRAMES : TEST_FRAMES;
    localparam integer CROSSING_WIDTH = $clog2(MEASURE_FRAMES + 1);
    localparam signed [23:0] AMPLITUDE = 24'sd1048576;
    localparam signed [23:0] THRESHOLD = 24'sd65536;
    localparam integer CROSSING_TOLERANCE = 3;

    reg [1:0] state = STARTUP;
    reg [$clog2(MAX_FRAMES + 1)-1:0] frame_count = 0;
    reg [5:0] tone_phase = 0;
    reg right_channel = 1'b0;
    reg left_ok = 1'b0;
    reg result_pass = 1'b0;
    reg [CROSSING_WIDTH-1:0] crossings = 0;
    reg have_polarity = 1'b0;
    reg last_positive = 1'b0;
    reg [23:0] active_peak = 0;
    reg [23:0] inactive_peak = 0;

    // Drive one channel at a time with a triangle at Fs/64 or Fs/32.
    wire playing = !reset && (state == SETTLE || state == MEASURE);
    wire [5:0] angle = right_channel ? {tone_phase[4:0], 1'b0} : tone_phase;
    wire [4:0] folded = angle[5] ? ~angle[4:0] : angle[4:0];
    wire signed [23:0] tone = $signed({3'b000, folded, 16'b0}) - AMPLITUDE;
    assign tx_left = playing && !right_channel ? tone : 24'sd0;
    assign tx_right = playing && right_channel ? tone : 24'sd0;
    assign pass = state == FINISHED && result_pass;
    assign fail = state == FINISHED && !result_pass;

    wire signed [23:0] active_sample = right_channel ? rx_right : rx_left;
    wire signed [23:0] inactive_sample = right_channel ? rx_left : rx_right;
    wire positive = active_sample >= THRESHOLD;
    wire negative = active_sample <= -THRESHOLD;
    wire outside_deadband = positive || negative;
    wire crossing = have_polarity && outside_deadband && (last_positive != positive);
    wire [CROSSING_WIDTH-1:0] crossings_after_sample = crossings + crossing;
    wire [23:0] active_magnitude = active_sample < 0 ? -active_sample : active_sample;
    wire [23:0] inactive_magnitude = inactive_sample < 0 ? -inactive_sample : inactive_sample;
    wire [23:0] active_peak_after_sample = active_magnitude > active_peak ?
                                           active_magnitude : active_peak;
    wire [23:0] inactive_peak_after_sample = inactive_magnitude > inactive_peak ?
                                             inactive_magnitude : inactive_peak;
    wire [11:0] measured_crossings = crossings_after_sample;
    wire [59:0] channel_metrics = {active_peak_after_sample, inactive_peak_after_sample,
                                   measured_crossings};
    // Require a dominant channel without treating small coupled signals as shorts.
    wire channel_ok = inactive_peak_after_sample <= (active_peak_after_sample >> 2) && (right_channel ?
        (crossings_after_sample >= MEASURE_FRAMES / 16 - CROSSING_TOLERANCE &&
         crossings_after_sample <= MEASURE_FRAMES / 16 + CROSSING_TOLERANCE) :
        (crossings_after_sample >= MEASURE_FRAMES / 32 - CROSSING_TOLERANCE &&
         crossings_after_sample <= MEASURE_FRAMES / 32 + CROSSING_TOLERANCE));

    always @(posedge clk) begin
        if (reset) begin
            state <= STARTUP;
            frame_count <= 0;
            tone_phase <= 0;
            right_channel <= 1'b0;
            left_ok <= 1'b0;
            result_pass <= 1'b0;
        end else if (frame_start) begin
            case (state)
                STARTUP: begin
                    if (frame_count == STARTUP_FRAMES - 1) begin
                        frame_count <= 0;
                        state <= SETTLE;
                    end else begin
                        frame_count <= frame_count + 1'b1;
                    end
                end
                SETTLE: begin
                    tone_phase <= tone_phase + 1'b1;
                    if (frame_count == SETTLE_FRAMES - 1) begin
                        frame_count <= 0;
                        crossings <= 0;
                        have_polarity <= 1'b0;
                        active_peak <= 0;
                        inactive_peak <= 0;
                        state <= MEASURE;
                    end else begin
                        frame_count <= frame_count + 1'b1;
                    end
                end
                MEASURE: begin
                    tone_phase <= tone_phase + 1'b1;
                    crossings <= crossings_after_sample;
                    active_peak <= active_peak_after_sample;
                    inactive_peak <= inactive_peak_after_sample;
                    if (outside_deadband) begin
                        have_polarity <= 1'b1;
                        last_positive <= positive;
                    end
                    if (frame_count == MEASURE_FRAMES - 1) begin
                        frame_count <= 0;
                        if (right_channel) begin
                            right_metrics <= channel_metrics;
                            result_pass <= left_ok && channel_ok;
                            state <= FINISHED;
                        end else begin
                            left_metrics <= channel_metrics;
                            left_ok <= channel_ok;
                            right_channel <= 1'b1;
                            tone_phase <= 0;
                            state <= SETTLE;
                        end
                    end else begin
                        frame_count <= frame_count + 1'b1;
                    end
                end
                default: begin
                    // Hold the result and keep transmitting silence.
                end
            endcase
        end
    end
endmodule
