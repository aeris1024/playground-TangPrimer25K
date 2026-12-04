module top #(
    parameter integer STARTUP_FRAMES = 32_768,
    parameter integer SETTLE_FRAMES = 512,
    parameter integer MEASURE_FRAMES = 2_048
) (
    input  wire clk,
    input  wire button_s1,
    input  wire adc_sdata,
    output wire adc_mclk,
    output wire adc_lrck,
    output wire adc_bclk,
    output wire dac_mclk,
    output wire dac_lrck,
    output wire dac_bclk,
    output wire dac_sdata,
    output wire led_ready,
    output wire led_done,
    output wire uart_tx_pin
);
    wire reset, frame_start;
    wire [23:0] rx_left, rx_right, tx_left, tx_right;
    wire [59:0] left_metrics, right_metrics;
    wire uart_busy, uart_start;
    wire [7:0] uart_data;

    assign adc_mclk = dac_mclk;
    assign adc_lrck = dac_lrck;
    assign adc_bclk = dac_bclk;

    i2s_master audio (
        .clk(clk),
        .mclk(dac_mclk),
        .bclk(dac_bclk),
        .lrck(dac_lrck),
        .sd_out(dac_sdata),
        .sd_in(adc_sdata),
        .frame_start(frame_start),
        .tx_left(tx_left),
        .tx_right(tx_right),
        .rx_left(rx_left),
        .rx_right(rx_right)
    );

    reset_sync reset_gen (
        .clk(clk), .pll_locked(1'b1), .reset_button(button_s1), .reset(reset)
    );

    loopback_bist #(
        .STARTUP_FRAMES(STARTUP_FRAMES),
        .SETTLE_FRAMES(SETTLE_FRAMES),
        .MEASURE_FRAMES(MEASURE_FRAMES)
    ) bist (
        .clk(clk), .reset(reset), .frame_start(frame_start),
        .rx_left(rx_left), .rx_right(rx_right), .tx_left(tx_left), .tx_right(tx_right),
        .pass(led_ready), .fail(led_done),
        .left_metrics(left_metrics), .right_metrics(right_metrics)
    );

    loopback_uart_report reporter (
        .clk(clk), .reset(reset), .done(led_ready || led_done), .result_pass(led_ready),
        .left_metrics(left_metrics), .right_metrics(right_metrics),
        .uart_busy(uart_busy), .uart_start(uart_start), .uart_data(uart_data)
    );

    uart_tx serial (
        .clk(clk), .reset(reset), .start(uart_start), .data(uart_data),
        .tx(uart_tx_pin), .busy(uart_busy)
    );
endmodule
