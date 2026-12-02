`timescale 1ns/1ps

module tb_top;
    // Floor of 64 ms / 8192 refreshes / 40 ns at 25 MHz.
    localparam integer MAX_REFRESH_GAP = 195;
    reg clk = 1'b0;
    reg reset_button = 1'b1;
    wire led_ready, led_done;
    wire uart_tx;
    wire sdram_clk, sdram_cs, sdram_ras_n, sdram_cas_n, sdram_we_n;
    wire [12:0] sdram_addr;
    wire [1:0] sdram_ba, sdram_dqm;
    wire [15:0] sdram_dq;
    wire model_init_ok;
    wire [31:0] refresh_count, write_bursts, read_bursts;
    wire integer periodic_refreshes [0:1];

    top #(.INIT_WAIT_CYCLES(8)) dut (.*);
    sdram_model #(.WORDS_PER_CHIP(256)) memory (
        .sdram_clk(sdram_clk), .sdram_cs(sdram_cs),
        .sdram_ras_n(sdram_ras_n), .sdram_cas_n(sdram_cas_n),
        .sdram_we_n(sdram_we_n), .sdram_addr(sdram_addr),
        .sdram_ba(sdram_ba), .sdram_dqm(sdram_dqm), .sdram_dq(sdram_dq),
        .init_ok(model_init_ok), .refresh_count(refresh_count),
        .write_burst_count(write_bursts), .read_burst_count(read_bursts)
    );
    sdram_refresh_monitor #(
        .DESIGN_NAME("006_sdram_init"), .MAX_GAP_CYCLES(MAX_REFRESH_GAP)
    ) refresh_monitor (
        .clk(sdram_clk), .enable(dut.init_done), .chip_select(sdram_cs),
        .command({sdram_ras_n, sdram_cas_n, sdram_we_n}),
        .refresh_count(periodic_refreshes), .max_gap()
    );

    always #10 clk = ~clk;

    initial begin
        repeat (6) @(posedge clk);
        reset_button = 1'b0;
        repeat (600) begin
            @(posedge clk); #1;
            if (dut.init_done) begin
                if (!model_init_ok || led_ready !== 1'b1 ||
                    led_done !== 1'b1 || refresh_count < 16) begin
                    $display("TEST 006_sdram_init ... FAIL (bad initialization sequence)");
                    $fatal(1);
                end
                repeat (3 * MAX_REFRESH_GAP) @(posedge sdram_clk);
                #1;
                if (periodic_refreshes[0] < 3 || periodic_refreshes[1] < 3) begin
                    $display("TEST 006_sdram_init ... FAIL (periodic refreshes chip0=%0d chip1=%0d)",
                             periodic_refreshes[0], periodic_refreshes[1]);
                    $fatal(1);
                end
                $display("TEST 006_sdram_init ... PASS");
                $finish;
            end
        end
        $display("TEST 006_sdram_init ... FAIL (timeout)");
        $fatal(1);
    end
endmodule
