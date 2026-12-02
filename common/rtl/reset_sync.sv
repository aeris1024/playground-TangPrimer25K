// Synchronizes asynchronous PLL lock and external active-high reset button
// into a glitch-free active-high synchronous reset in the target clock domain.
module reset_sync (
    input  wire clk,
    input  wire pll_locked,
    input  wire reset_button,
    output wire reset
);
    reg [1:0] button_sync = 2'b00;
    reg [1:0] lock_sync = 2'b00;
    reg [2:0] reset_hold = 3'b000;

    always @(posedge clk) begin
        button_sync <= {button_sync[0], reset_button};
        lock_sync <= {lock_sync[0], pll_locked};
        if (!lock_sync[1] || button_sync[1])
            reset_hold <= 3'b000;
        else
            reset_hold <= {reset_hold[1:0], 1'b1};
    end

    assign reset = !reset_hold[2];
endmodule
