module tone_sequencer #(
    parameter integer STARTUP_FRAMES = 32_768,
    parameter integer TEST_TONE_FRAMES = 12_207,
    parameter integer STEP_FRAMES = 9_766
) (
    input  wire clk,
    input  wire frame_start,
    input  wire triangle_melody,
    input  wire bass_enabled,
    output reg signed [23:0] left_sample,
    output reg signed [23:0] right_sample
);
    localparam integer RIGHT_START = STARTUP_FRAMES + TEST_TONE_FRAMES;
    localparam integer MELODY_START = RIGHT_START + TEST_TONE_FRAMES;
    // Phase steps rounded from f_note * 2^24 / (50 MHz / 1024).
    localparam [23:0] G4 = 24'd134688, A4 = 24'd151183, C5 = 24'd179788;
    localparam [23:0] D5 = 24'd201805, E5 = 24'd226518, G5 = 24'd269377;
    localparam signed [23:0] AMPLITUDE = 24'sd1048576;

    reg [$clog2(MELODY_START + 1)-1:0] startup_frame = 0;
    reg [$clog2(STEP_FRAMES + 1)-1:0] step_frame = 0;
    reg [2:0] step_index = 3'd0;
    reg [23:0] phase = 24'd0;
    reg [23:0] bass_phase = 24'd0;
    reg [23:0] note_step;
    wire playing = startup_frame == MELODY_START;

    function automatic signed [23:0] triangle(input [23:0] angle);
        reg [20:0] folded;
        begin
            folded = angle[23] ? ~angle[22:2] : angle[22:2];
            triangle = $signed({3'b000, folded}) - AMPLITUDE;
        end
    endfunction

    wire signed [23:0] triangle_voice = triangle(phase);
    wire signed [23:0] square_voice = phase[23] ? -AMPLITUDE : AMPLITUDE;
    wire signed [23:0] bass_voice = triangle(bass_phase);
    wire signed [23:0] melody = triangle_melody ? triangle_voice : square_voice;
    wire signed [23:0] bass = bass_enabled ? (bass_voice >>> 1) : 24'sd0;
    wire signed [23:0] mix = melody + bass;

    always_comb begin
        case (step_index)
            3'd0: note_step = C5;
            3'd1, 3'd3: note_step = E5;
            3'd2: note_step = G5;
            3'd4, 3'd6: note_step = D5;
            3'd5: note_step = A4;
            default: note_step = G4;
        endcase
    end

    always @* begin
        left_sample = 24'sd0;
        right_sample = 24'sd0;
        if (playing) begin
            left_sample = mix;
            right_sample = mix;
        end else if (startup_frame >= RIGHT_START) begin
            right_sample = triangle_voice;
        end else if (startup_frame >= STARTUP_FRAMES) begin
            left_sample = triangle_voice;
        end
    end

    always @(posedge clk) begin
        if (frame_start) begin
            if (playing) begin
                phase <= phase + note_step;
                bass_phase <= bass_phase + (note_step >> 1);
                if (step_frame == STEP_FRAMES - 1) begin
                    step_frame <= 0;
                    step_index <= step_index + 3'd1;
                end else begin
                    step_frame <= step_frame + 1'b1;
                end
            end else begin
                startup_frame <= startup_frame + 1'b1;
                if (startup_frame >= RIGHT_START)
                    phase <= phase + E5;
                else if (startup_frame >= STARTUP_FRAMES)
                    phase <= phase + A4;
            end
        end
    end
endmodule
