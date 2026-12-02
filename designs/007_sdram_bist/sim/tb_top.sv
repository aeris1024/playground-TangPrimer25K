`timescale 1ns/1ps

module tb_top;
    localparam integer TEST_BURSTS = 32;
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

    top #(
        .INIT_WAIT_CYCLES(8), .REFRESH_INTERVAL_CYCLES(40),
        .TOTAL_BURSTS(TEST_BURSTS)
    ) dut (.*);
    sdram_model #(.WORDS_PER_CHIP(1024)) memory (
        .sdram_clk(sdram_clk), .sdram_cs(sdram_cs),
        .sdram_ras_n(sdram_ras_n), .sdram_cas_n(sdram_cas_n),
        .sdram_we_n(sdram_we_n), .sdram_addr(sdram_addr),
        .sdram_ba(sdram_ba), .sdram_dqm(sdram_dqm), .sdram_dq(sdram_dq),
        .init_ok(model_init_ok), .refresh_count(refresh_count),
        .write_burst_count(write_bursts), .read_burst_count(read_bursts)
    );

    // Direct controller harness to verify Chip 0/1, Banks 0-3, Row > 0,
    // byte-masked writes, READ with non-zero write_mask, and 8-word alignment.
    reg         u_reset = 1'b1;
    reg         u_cmd_valid = 1'b0;
    wire        u_cmd_ready;
    reg         u_cmd_write = 1'b0;
    reg  [24:0] u_cmd_address = 25'd0;
    reg  [1:0]  u_write_mask = 2'b00;
    wire [2:0]  u_write_index;
    reg  [15:0] u_write_buf [0:7];
    wire [15:0] u_write_data = u_write_buf[u_write_index];
    wire        u_read_valid;
    wire [15:0] u_read_data;
    wire [2:0]  u_read_index;
    wire        u_cmd_done;
    wire        u_init_done;
    wire        u_cs, u_ras_n, u_cas_n, u_we_n;
    wire [12:0] u_addr;
    wire [1:0]  u_ba, u_dqm;
    wire [15:0] u_dq;
    wire        u_model_init_ok;
    wire [31:0] u_refresh_count, u_write_bursts, u_read_bursts;
    reg  [15:0] u_read_buf [0:7];
    integer     u_idx;

    sdram_controller #(
        .INIT_WAIT_CYCLES(8),
        .REFRESH_INTERVAL_CYCLES(40)
    ) unit_ctrl (
        .clk(dut.sys_clk), .reset(u_reset),
        .cmd_valid(u_cmd_valid), .cmd_ready(u_cmd_ready),
        .cmd_write(u_cmd_write), .cmd_address(u_cmd_address),
        .write_data(u_write_data), .write_mask(u_write_mask),
        .write_index(u_write_index),
        .read_valid(u_read_valid), .read_data(u_read_data),
        .read_index(u_read_index), .cmd_done(u_cmd_done),
        .busy(), .init_done(u_init_done),
        .sdram_cs(u_cs), .sdram_ras_n(u_ras_n),
        .sdram_cas_n(u_cas_n), .sdram_we_n(u_we_n),
        .sdram_addr(u_addr), .sdram_ba(u_ba),
        .sdram_dqm(u_dqm), .sdram_dq(u_dq)
    );

    sdram_model #(.WORDS_PER_CHIP(16384)) unit_memory (
        .sdram_clk(sdram_clk), .sdram_cs(u_cs),
        .sdram_ras_n(u_ras_n), .sdram_cas_n(u_cas_n),
        .sdram_we_n(u_we_n), .sdram_addr(u_addr),
        .sdram_ba(u_ba), .sdram_dqm(u_dqm), .sdram_dq(u_dq),
        .init_ok(u_model_init_ok), .refresh_count(u_refresh_count),
        .write_burst_count(u_write_bursts), .read_burst_count(u_read_bursts)
    );

    always #10 clk = ~clk;

    task automatic do_write(
        input [24:0] address,
        input [15:0] base_val,
        input [1:0]  mask
    );
        integer k;
        begin
            for (k = 0; k < 8; k = k + 1)
                u_write_buf[k] = base_val + k[15:0];
            @(posedge dut.sys_clk);
            while (!u_cmd_ready) @(posedge dut.sys_clk);
            u_cmd_address <= address;
            u_cmd_write <= 1'b1;
            u_write_mask <= mask;
            u_cmd_valid <= 1'b1;
            @(posedge dut.sys_clk);
            while (!u_cmd_ready) @(posedge dut.sys_clk);
            u_cmd_valid <= 1'b0;
            while (!u_cmd_done) @(posedge dut.sys_clk);
        end
    endtask

    task automatic do_read_check(
        input [24:0] address,
        input [15:0] exp_base,
        input [1:0]  drive_mask_during_read
    );
        integer k;
        integer beats;
        begin
            beats = 0;
            for (k = 0; k < 8; k = k + 1)
                u_read_buf[k] = 16'hxxxx;
            @(posedge dut.sys_clk);
            while (!u_cmd_ready) @(posedge dut.sys_clk);
            u_cmd_address <= address;
            u_cmd_write <= 1'b0;
            u_write_mask <= drive_mask_during_read;
            u_cmd_valid <= 1'b1;
            @(posedge dut.sys_clk);
            while (!u_cmd_ready) @(posedge dut.sys_clk);
            u_cmd_valid <= 1'b0;
            while (!u_cmd_done) begin
                @(posedge dut.sys_clk);
                #1;
                if (u_read_valid) begin
                    u_read_buf[u_read_index] = u_read_data;
                    beats = beats + 1;
                end
            end
            if (beats != 8) begin
                $display("TEST 007_sdram_bist ... FAIL (controller read beats=%0d at 0x%07x)",
                         beats, address);
                $fatal(1);
            end
            for (k = 0; k < 8; k = k + 1) begin
                if (u_read_buf[k] !== (exp_base + k[15:0])) begin
                    $display("TEST 007_sdram_bist ... FAIL (addr=0x%07x idx=%0d exp=0x%04x got=0x%04x)",
                             address, k, exp_base + k[15:0], u_read_buf[k]);
                    $fatal(1);
                end
            end
        end
    endtask

    task automatic verify_controller_corners;
        integer k;
        begin
            for (k = 0; k < 8; k = k + 1)
                u_write_buf[k] = 16'h0000;
            repeat (4) @(posedge dut.sys_clk);
            u_reset <= 1'b0;
            while (!u_init_done) @(posedge dut.sys_clk);

            // 1. Chip 0 vs Chip 1 isolation (same row/bank/col, different sdram_cs)
            do_write(25'h000_0000, 16'h1000, 2'b00);
            do_write(25'h100_0000, 16'h9000, 2'b00);
            do_read_check(25'h000_0000, 16'h1000, 2'b00);
            // Drive non-zero write_mask during READ to prove DQM does not leak!
            do_read_check(25'h100_0000, 16'h9000, 2'b11);

            // 2. Banks 1, 2, 3 and Row 3 isolation
            do_write(25'h000_0200, 16'h2100, 2'b00); // Bank 1, Row 0
            do_write(25'h000_0400, 16'h3200, 2'b00); // Bank 2, Row 0
            do_write(25'h000_0600, 16'h4300, 2'b00); // Bank 3, Row 0
            do_write(25'h000_1800, 16'h5400, 2'b00); // Bank 0, Row 3
            do_read_check(25'h000_0200, 16'h2100, 2'b01);
            do_read_check(25'h000_0400, 16'h3200, 2'b10);
            do_read_check(25'h000_0600, 16'h4300, 2'b11);
            do_read_check(25'h000_1800, 16'h5400, 2'b00);
            // Verify Bank 0 Row 0 was untouched
            do_read_check(25'h000_0000, 16'h1000, 2'b00);

            // 3. Byte-masked writes (DQM[0] masks low byte, DQM[1] masks high byte)
            do_write(25'h000_0010, 16'ha050, 2'b00); // initial: a050..a057
            do_write(25'h000_0010, 16'h33f0, 2'b01); // mask low byte -> 3350..3357
            do_read_check(25'h000_0010, 16'h3350, 2'b11);
            do_write(25'h000_0010, 16'h7720, 2'b10); // mask high byte -> 3320..3327
            do_read_check(25'h000_0010, 16'h3320, 2'b11);
            do_write(25'h000_0010, 16'hdead, 2'b11); // mask both bytes -> unchanged
            do_read_check(25'h000_0010, 16'h3320, 2'b00);

            // 4. Unaligned address near row end (col 508 -> normalized to col 504..511)
            do_write(25'h000_01fc, 16'h6600, 2'b00);
            do_read_check(25'h000_01f8, 16'h6600, 2'b00);
            // Confirm col 0 was not clobbered by wraparound
            do_read_check(25'h000_0000, 16'h1000, 2'b00);

            if (!u_model_init_ok || u_refresh_count < 18) begin
                $display("TEST 007_sdram_bist ... FAIL (controller refresh check failed: %0d)",
                         u_refresh_count);
                $fatal(1);
            end
        end
    endtask

    initial begin
        repeat (6) @(posedge clk);
        reset_button = 1'b0;
        repeat (40_000) begin
            @(posedge clk); #1;
            if (dut.bist_done) begin
                if (!dut.bist_pass || dut.bist_fail ||
                    led_ready !== 1'b1 || led_done !== 1'b0 ||
                    dut.error_count != 0 ||
                    !model_init_ok || write_bursts != 8 * (TEST_BURSTS + 20) ||
                    read_bursts != 8 * (TEST_BURSTS + 20)) begin
                    $display("TEST 007_sdram_bist ... FAIL (errors=%0d wr=%0d rd=%0d)",
                             dut.error_count, write_bursts, read_bursts);
                    $fatal(1);
                end
                verify_controller_corners();
                $display("TEST 007_sdram_bist ... PASS");
                $finish;
            end
        end
        $display("TEST 007_sdram_bist ... FAIL (timeout, phase=%0d)", dut.progress);
        $fatal(1);
    end
endmodule
