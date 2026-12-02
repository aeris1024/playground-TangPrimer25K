// Checks periodic AUTO REFRESH on the SDRAM command bus after initialization.
module sdram_refresh_monitor #(
    parameter DESIGN_NAME = "",
    parameter integer MAX_GAP_CYCLES = 195
) (
    input wire       clk,
    input wire       enable,
    input wire       chip_select,
    input wire [2:0] command,
    output integer   refresh_count [0:1],
    output integer   max_gap [0:1]
);
    integer age [0:1];
    integer chip;

    always @(posedge clk) begin
        for (chip = 0; chip < 2; chip = chip + 1) begin
            if (!enable) begin
                age[chip] <= 0;
                refresh_count[chip] <= 0;
                max_gap[chip] <= 0;
            end else if (command === 3'b001 && chip_select === chip[0]) begin
                // The age includes this edge, including for the first refresh.
                if (age[chip] + 1 > max_gap[chip])
                    max_gap[chip] <= age[chip] + 1;
                age[chip] <= 0;
                refresh_count[chip] <= refresh_count[chip] + 1;
            end else if (age[chip] + 1 >= MAX_GAP_CYCLES) begin
                $display("TEST %0s ... FAIL (chip %0d missed refresh deadline of %0d cycles)",
                         DESIGN_NAME, chip, MAX_GAP_CYCLES);
                $fatal(1);
            end else begin
                age[chip] <= age[chip] + 1;
            end
        end
    end
endmodule
