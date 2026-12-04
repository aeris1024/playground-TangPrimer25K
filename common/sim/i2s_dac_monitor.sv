`timescale 1ns/1ps

module i2s_dac_monitor #(
    parameter TEST_NAME = "i2s"
) (
    input  wire bclk,
    input  wire lrck,
    input  wire sdata,
    output reg [23:0] left_sample,
    output reg [23:0] right_sample,
    output integer frames = 0
);
    task automatic read_slot(input bit channel, output reg [23:0] sample);
        for (integer bit_number = 0; bit_number < 32; bit_number = bit_number + 1) begin
            @(posedge bclk);
            if (lrck !== channel) begin
                $display("TEST %s ... FAIL (LRCK in slot %0d bit %0d)", TEST_NAME,
                         channel, bit_number);
                $fatal(1);
            end
            if (bit_number >= 1 && bit_number <= 24) begin
                sample = {sample[22:0], sdata};
            end else if (sdata !== 1'b0) begin
                $display("TEST %s ... FAIL (I2S delay or padding bit %0d)", TEST_NAME,
                         bit_number);
                $fatal(1);
            end
        end
    endtask

    initial begin
        forever begin
            read_slot(1'b0, left_sample);
            read_slot(1'b1, right_sample);
            frames = frames + 1;
        end
    end
endmodule
