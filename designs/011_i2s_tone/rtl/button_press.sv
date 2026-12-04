module button_press #(
    parameter integer DEBOUNCE_CYCLES = 500_000
) (
    input  wire clk,
    input  wire button,
    output reg  pressed
);
    reg [1:0] synced = 2'b00;
    reg stable = 1'b0;
    reg [$clog2(DEBOUNCE_CYCLES + 1)-1:0] count = 0;

    initial pressed = 1'b0;

    always @(posedge clk) begin
        synced <= {synced[0], button};
        pressed <= 1'b0;
        if (synced[1] == stable) begin
            count <= 0;
        end else if (count == DEBOUNCE_CYCLES - 1) begin
            count <= 0;
            stable <= synced[1];
            pressed <= synced[1];
        end else begin
            count <= count + 1'b1;
        end
    end
endmodule
