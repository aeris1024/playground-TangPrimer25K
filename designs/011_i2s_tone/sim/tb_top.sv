`timescale 1ns/1ps

module tb_top;
    localparam integer STARTUP_FRAMES = 3;
    localparam integer TEST_TONE_FRAMES = 12;
    localparam integer STEP_FRAMES = 24;
    localparam integer RIGHT_START = STARTUP_FRAMES + TEST_TONE_FRAMES;
    localparam integer MELODY_START = RIGHT_START + TEST_TONE_FRAMES;

    reg clk = 1'b0;
    reg button_s1 = 1'b0;
    reg button_s2 = 1'b0;
    wire dac_mclk, dac_lrck, dac_bclk, dac_sdata;
    wire [23:0] left_sample, right_sample;
    wire [31:0] frames;

    top #(
        .STARTUP_FRAMES(STARTUP_FRAMES), .TEST_TONE_FRAMES(TEST_TONE_FRAMES),
        .STEP_FRAMES(STEP_FRAMES), .DEBOUNCE_CYCLES(8)
    ) dut (.*);
    i2s_dac_monitor #(.TEST_NAME("011_i2s_tone")) dac (
        .bclk(dac_bclk), .lrck(dac_lrck), .sdata(dac_sdata),
        .left_sample(left_sample), .right_sample(right_sample), .frames(frames)
    );

    always #10 clk = ~clk;

    task automatic fail(input string reason);
        $display("TEST 011_i2s_tone ... FAIL (frame %0d: %s)", frames, reason);
        $fatal(1);
    endtask

    function automatic integer triangle(input integer angle);
        if (angle < (1 << 23))
            triangle = angle / 4 - (1 << 20);
        else
            triangle = ((1 << 24) - 1 - angle) / 4 - (1 << 20);
    endfunction

    // Compare decoded DAC words against a sample model through a full loop.
    reg use_triangle = 1'b0;
    reg use_bass = 1'b0;
    integer note_step [0:7];
    integer melody_phase = 0;
    integer bass_phase = 0;
    integer expected_left, expected_right;
    integer increment, step_index;
    integer frame = 0;
    initial begin
        note_step[0] = 179788;
        note_step[1] = 226518;
        note_step[2] = 269377;
        note_step[3] = 226518;
        note_step[4] = 201805;
        note_step[5] = 151183;
        note_step[6] = 201805;
        note_step[7] = 134688;
        forever begin
            wait (frames == frame + 1);
            expected_left = 0;
            expected_right = 0;
            increment = 0;
            if (frame >= MELODY_START) begin
                step_index = ((frame - MELODY_START) / STEP_FRAMES) % 8;
                increment = note_step[step_index];
                expected_left = use_triangle ? triangle(melody_phase) :
                                (melody_phase < (1 << 23) ? 1048576 : -1048576);
                if (use_bass)
                    expected_left = expected_left + (triangle(bass_phase) >>> 1);
                expected_right = expected_left;
                bass_phase = (bass_phase + increment / 2) % (1 << 24);
            end else if (frame >= RIGHT_START) begin
                expected_right = triangle(melody_phase);
                increment = 226518;
            end else if (frame >= STARTUP_FRAMES) begin
                expected_left = triangle(melody_phase);
                increment = 151183;
            end
            if ($signed(left_sample) !== expected_left || $signed(right_sample) !== expected_right)
                fail($sformatf("PCM left=%0d expected=%0d, right=%0d expected=%0d",
                              $signed(left_sample), expected_left, $signed(right_sample), expected_right));
            melody_phase = (melody_phase + increment) % (1 << 24);
            frame = frame + 1;
        end
    end

    initial begin
        wait (frames == MELODY_START + 8 * STEP_FRAMES + 4);

        // Reject a short pulse and keep each frame consistent when changing
        // the controls in the middle of a stereo pair.
        @(posedge dac_lrck);
        button_s1 = 1'b1;
        #40 button_s1 = 1'b0;
        repeat (4) @(negedge dac_lrck);
        @(posedge dac_lrck);
        button_s1 = 1'b1;
        @(negedge dac_lrck);
        use_triangle = 1'b1;
        repeat (4) @(posedge dac_lrck);
        button_s2 = 1'b1;
        @(negedge dac_lrck);
        use_bass = 1'b1;
        repeat (4) @(posedge dac_lrck);
        button_s1 = 1'b0;
        button_s2 = 1'b0;
        repeat (4) @(posedge dac_lrck);
        button_s1 = 1'b1;
        button_s2 = 1'b1;
        @(negedge dac_lrck);
        use_triangle = 1'b0;
        use_bass = 1'b0;
        repeat (4) @(negedge dac_lrck);
        $display("TEST 011_i2s_tone ... PASS");
        $finish;
    end

    initial begin
        #6_000_000;
        fail("timeout");
    end
endmodule
