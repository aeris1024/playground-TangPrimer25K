module loopback_uart_report (
    input  wire clk,
    input  wire reset,
    input  wire done,
    input  wire result_pass,
    input  wire [59:0] left_metrics,
    input  wire [59:0] right_metrics,
    input  wire uart_busy,
    output wire uart_start,
    output wire [7:0] uart_data
);
    // Three hexadecimal fields per excitation: peak, opposite peak, crossings.
    localparam PREFIX = "TEST 010_i2s_loopback ";
    localparam integer METRICS_BYTES = 17;
    localparam integer MESSAGE_BYTES = $bits(PREFIX) / 8 + 4 + 2 * (3 + METRICS_BYTES) + 2;
    localparam integer MESSAGE_BITS = MESSAGE_BYTES * 8;
    reg reported = 1'b0;
    reg [$clog2(MESSAGE_BYTES + 1)-1:0] bytes_left = 0;
    reg [MESSAGE_BITS-1:0] message;

    function automatic [7:0] hex_digit(input [3:0] value);
        hex_digit = value < 10 ? "0" + value : "A" + value - 10;
    endfunction

    function automatic [METRICS_BYTES*8-1:0] format_metrics(input [59:0] metrics);
        begin
            format_metrics = {
                hex_digit(metrics[59:56]), hex_digit(metrics[55:52]),
                hex_digit(metrics[51:48]), hex_digit(metrics[47:44]),
                hex_digit(metrics[43:40]), hex_digit(metrics[39:36]), "/",
                hex_digit(metrics[35:32]), hex_digit(metrics[31:28]),
                hex_digit(metrics[27:24]), hex_digit(metrics[23:20]),
                hex_digit(metrics[19:16]), hex_digit(metrics[15:12]), "/",
                hex_digit(metrics[11:8]), hex_digit(metrics[7:4]), hex_digit(metrics[3:0])
            };
        end
    endfunction

    assign uart_start = !reset && bytes_left != 0 && !uart_busy;
    assign uart_data = message[MESSAGE_BITS-1 -: 8];

    always @(posedge clk) begin
        if (reset) begin
            reported <= 1'b0;
            bytes_left <= 0;
        end else if (done && !reported) begin
            reported <= 1'b1;
            bytes_left <= MESSAGE_BYTES;
            message <= {PREFIX, (result_pass ? "PASS" : "FAIL"),
                        " L=", format_metrics(left_metrics),
                        " R=", format_metrics(right_metrics), 8'h0d, 8'h0a};
        end else if (uart_start) begin
            bytes_left <= bytes_left - 1'b1;
            message <= {message[MESSAGE_BITS-9:0], 8'd0};
        end
    end
endmodule
