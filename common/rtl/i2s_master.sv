// 24-bit stereo I2S with 32 BCLKs per channel.
module i2s_master (
    input  wire        clk,
    output wire        mclk,
    output wire        bclk,
    output wire        lrck,
    output reg         sd_out,
    input  wire        sd_in,
    output wire        frame_start,
    input  wire [23:0] tx_left,
    input  wire [23:0] tx_right,
    output reg  [23:0] rx_left,
    output reg  [23:0] rx_right
);
    // From 50 MHz: 12.5 MHz MCLK, 3.125 MHz BCLK, 48.828125 kHz LRCK.
    reg [9:0] phase = 10'd0;
    wire [4:0] bit_in_slot = phase[8:4];
    wire data_bit = bit_in_slot >= 5'd1 && bit_in_slot <= 5'd24;
    reg [23:0] tx_shift = 24'd0;
    reg [23:0] tx_right_saved = 24'd0;
    reg [23:0] rx_shift = 24'd0;

    assign mclk = phase[1];
    assign bclk = phase[3];
    assign lrck = phase[9];
    assign frame_start = (phase == 10'd0);

    initial begin
        sd_out = 1'b0;
        rx_left = 24'd0;
        rx_right = 24'd0;
    end

    always @(posedge clk) begin
        phase <= phase + 10'd1;

        // Change SDOUT in the low half of BCLK. I2S leaves the first bit
        // after each LRCK transition empty, then sends the sample MSB first.
        if (phase[3:0] == 4'd0) begin
            sd_out <= data_bit && tx_shift[23];
            if (frame_start) begin
                tx_shift <= tx_left;
                tx_right_saved <= tx_right;
            end else if (bit_in_slot == 5'd0) begin
                tx_shift <= tx_right_saved;
            end else if (data_bit) begin
                tx_shift <= {tx_shift[22:0], 1'b0};
            end
        end

        // The ADC launches on falling BCLK. Read during the high half,
        // using an enable in the same 50 MHz domain as the output clocks.
        if (phase[3:0] == 4'd9 && data_bit) begin
            rx_shift <= {rx_shift[22:0], sd_in};
            if (bit_in_slot == 5'd24) begin
                if (lrck)
                    rx_right <= {rx_shift[22:0], sd_in};
                else
                    rx_left <= {rx_shift[22:0], sd_in};
            end
        end
    end
endmodule
