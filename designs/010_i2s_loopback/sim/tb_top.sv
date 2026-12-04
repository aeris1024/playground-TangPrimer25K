`timescale 1ns/1ps

module tb_top;
    localparam integer NO_CABLE = 0, STRAIGHT = 1, SWAPPED = 2;
    localparam integer MONO = 3, STUCK_DC = 4, NO_RIGHT = 5, CROSSTALK = 6;

    reg clk = 1'b0;
    reg button_s1 = 1'b0;
    reg adc_sdata = 1'b0;
    wire led_ready, led_done, uart_tx_pin;
    wire adc_mclk, adc_lrck, adc_bclk;
    wire dac_mclk, dac_lrck, dac_bclk, dac_sdata;
    wire [23:0] left_sample, right_sample;
    wire [31:0] frames;

    top #(.STARTUP_FRAMES(8), .SETTLE_FRAMES(16), .MEASURE_FRAMES(256)) dut (.*);
    i2s_dac_monitor #(.TEST_NAME("010_i2s_loopback")) dac (
        .bclk(dac_bclk), .lrck(dac_lrck), .sdata(dac_sdata),
        .left_sample(left_sample), .right_sample(right_sample), .frames(frames)
    );

    always #10 clk = ~clk;

    task automatic fail(input string reason);
        $display("TEST 010_i2s_loopback ... FAIL (%s)", reason);
        $fatal(1);
    endtask

    always @(negedge clk) begin
        if ({adc_mclk, adc_bclk, adc_lrck} !== {dac_mclk, dac_bclk, dac_lrck})
            fail("ADC and DAC clocks differ");
    end

    time mclk_edge = 0;
    time bclk_edge = 0;
    always @(posedge dac_mclk) begin
        if (mclk_edge != 0 && $time - mclk_edge != 80)
            fail("MCLK period");
        mclk_edge = $time;
    end
    always @(posedge dac_bclk) begin
        if (bclk_edge != 0 && $time - bclk_edge != 320)
            fail("BCLK period");
        bclk_edge = $time;
    end

    task automatic drive_adc_slot(input reg [23:0] sample);
        // Add an ADC-like output delay and drive nonzero bits outside the word.
        #40 adc_sdata = 1'b1;
        for (integer bit_number = 23; bit_number >= 0; bit_number = bit_number - 1) begin
            @(negedge adc_bclk);
            #40 adc_sdata = sample[bit_number];
        end
        @(negedge adc_bclk);
        #40 adc_sdata = 1'b1;
    endtask

    integer cable = NO_CABLE;
    reg signed [23:0] left_history [0:2];
    reg signed [23:0] right_history [0:2];
    wire signed [23:0] returned_left = (left_history[2] >>> 2) + 24'sd400;
    wire signed [23:0] returned_right = (right_history[2] >>> 2) - 24'sd700;

    always @(frames) begin
        left_history[0] <= left_sample;
        left_history[1] <= left_history[0];
        left_history[2] <= left_history[1];
        right_history[0] <= right_sample;
        right_history[1] <= right_history[0];
        right_history[2] <= right_history[1];
    end

    reg [23:0] next_adc_left, next_adc_right;
    initial begin
        for (integer i = 0; i < 3; i = i + 1) begin
            left_history[i] = 0;
            right_history[i] = 0;
        end
        forever begin
            case (cable)
                STRAIGHT: {next_adc_left, next_adc_right} = {returned_left, returned_right};
                SWAPPED:  {next_adc_left, next_adc_right} = {returned_right, returned_left};
                MONO: begin
                    next_adc_left = returned_left + returned_right;
                    next_adc_right = next_adc_left;
                end
                STUCK_DC: {next_adc_left, next_adc_right} = {24'h0a0000, 24'hf60000};
                NO_RIGHT: {next_adc_left, next_adc_right} = {returned_left, 24'd0};
                CROSSTALK: begin
                    next_adc_left = returned_left + (right_history[2] >>> 5);
                    next_adc_right = returned_right + (left_history[2] >>> 5);
                end
                default:  {next_adc_left, next_adc_right} = 48'd0;
            endcase
            drive_adc_slot(next_adc_left);
            @(posedge adc_lrck);
            drive_adc_slot(next_adc_right);
            @(negedge adc_lrck);
        end
    end

    task automatic expect_result(input bit expected_pass);
        integer latched_frame;
        begin
            wait (led_ready || led_done);
            if ({led_ready, led_done} !== {expected_pass, !expected_pass})
                fail($sformatf("cable mode=%0d expected pass=%b", cable, expected_pass));
            latched_frame = frames;
            wait (frames == latched_frame + 3);
            if ({led_ready, led_done} !== {expected_pass, !expected_pass})
                fail("result did not latch");
            if ({left_sample, right_sample} !== 48'd0)
                fail("DAC did not mute after the test");
        end
    endtask

    task automatic rerun(input integer next_cable);
        @(negedge clk);
        cable = next_cable;
        button_s1 = 1'b1;
        repeat (8) @(negedge clk);
        if ({led_ready, led_done} !== 2'b00)
            fail("S1 did not clear the result");
        button_s1 = 1'b0;
    endtask

    task automatic expect_uart(input bit expected_pass);
        localparam integer BIT_PERIOD_NS = 8_680;
        reg [7:0] received;
        integer left_peak, left_opposite, left_crossings;
        integer right_peak, right_opposite, right_crossings;
        string line, verdict;
        begin
            line = "";
            received = 0;
            while (received != 8'h0a) begin
                @(negedge uart_tx_pin);
                #(BIT_PERIOD_NS / 2);
                if (uart_tx_pin !== 1'b0)
                    fail("UART start bit");
                for (integer bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                    #BIT_PERIOD_NS received[bit_index] = uart_tx_pin;
                end
                #BIT_PERIOD_NS;
                if (uart_tx_pin !== 1'b1)
                    fail("UART stop bit");
                line = {line, received};
            end
            if ($sscanf(line, "TEST 010_i2s_loopback %s L=%h/%h/%h R=%h/%h/%h",
                        verdict, left_peak, left_opposite, left_crossings,
                        right_peak, right_opposite, right_crossings) != 7)
                fail($sformatf("invalid UART result: %s", line));
            if (expected_pass) begin
                if (verdict != "PASS" || left_peak != 'h3fe70 || left_opposite != 'h2bc ||
                    right_peak != 'h402bc || right_opposite != 'h190 ||
                    left_crossings < 7 || left_crossings > 8 ||
                    right_crossings < 15 || right_crossings > 16)
                    fail($sformatf("unexpected UART PASS data: %s", line));
            end else if (verdict != "FAIL" || left_peak != 0 || left_opposite != 0 ||
                         left_crossings != 0 || right_peak != 0 || right_opposite != 0 ||
                         right_crossings != 0) begin
                fail($sformatf("unexpected UART FAIL data: %s", line));
            end
        end
    endtask

    initial begin
        wait (frames == 1);
        if ({left_sample, right_sample} !== 48'd0)
            fail("initial DAC frame must be silent");
        fork
            expect_result(1'b0);
            expect_uart(1'b0);
        join
        rerun(STRAIGHT);
        fork
            expect_result(1'b1);
            expect_uart(1'b1);
        join
        rerun(SWAPPED);
        expect_result(1'b0);
        rerun(MONO);
        expect_result(1'b0);
        rerun(STUCK_DC);
        expect_result(1'b0);
        rerun(NO_RIGHT);
        expect_result(1'b0);
        rerun(CROSSTALK);
        expect_result(1'b1);
        rerun(STRAIGHT);
        expect_result(1'b1);
        $display("TEST 010_i2s_loopback ... PASS");
        $finish;
    end

    initial begin
        #120_000_000;
        fail("timeout");
    end
endmodule
