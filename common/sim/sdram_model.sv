// Behavioral SDR SDRAM model for dual-chip Tang 40-pin SDRAM module tests.
// Validates initialization sequence, JEDEC BL1/CAS3 mode register encoding,
// per-byte DQM masking, bank open/close rules, and cycle timing constraints
// while storing a configurable address window per 32 MB chip.
module sdram_model #(
    parameter integer WORDS_PER_CHIP = 4096,
    parameter integer CAS_LATENCY = 3,
    parameter integer MIN_T_RP = 2,
    parameter integer MIN_T_RCD = 2,
    parameter integer MIN_T_RC = 5,
    parameter integer MIN_T_MRD = 3,
    parameter integer MIN_T_WR = 2
) (
    input  wire        sdram_clk,
    input  wire        sdram_cs,
    input  wire        sdram_ras_n,
    input  wire        sdram_cas_n,
    input  wire        sdram_we_n,
    input  wire [12:0] sdram_addr,
    input  wire [1:0]  sdram_ba,
    input  wire [1:0]  sdram_dqm,
    inout  wire [15:0] sdram_dq,
    output wire        init_ok,
    output reg  [31:0] refresh_count = 32'd0,
    output reg  [31:0] write_burst_count = 32'd0,
    output reg  [31:0] read_burst_count = 32'd0
);
    localparam [2:0]
        CMD_MRS     = 3'b000,
        CMD_REFRESH = 3'b001,
        CMD_PRE     = 3'b010,
        CMD_ACT     = 3'b011,
        CMD_WRITE   = 3'b100,
        CMD_READ    = 3'b101;

    reg [15:0] memory [0:2*WORDS_PER_CHIP-1];
    reg [12:0] open_row [0:7];
    reg [7:0]  row_open = 8'h00;
    reg [3:0]  refresh_by_chip [0:1];
    reg [1:0]  precharged = 2'b00;
    reg [1:0]  mode_loaded = 2'b00;

    reg        dq_output_enable = 1'b0;
    reg [1:0]  dq_mask = 2'b11;
    reg [15:0] dq_output = 16'h0000;
    reg        read_pipe_valid [0:CAS_LATENCY-2];
    reg [15:0] read_pipe_data [0:CAS_LATENCY-2];
    reg [1:0]  dqm_delay_0 = 2'b11;
    reg [1:0]  dqm_delay_1 = 2'b11;

    integer cycle_count = 0;
    integer earliest_after_pre [0:1];
    integer earliest_after_ref [0:1];
    integer earliest_after_mrs [0:1];
    integer earliest_rw_after_act [0:7];

    integer i;
    integer pipe_index;
    integer index_value;
    reg [2:0] bank_id;

    assign sdram_dq[7:0]  = (dq_output_enable && !dq_mask[0]) ? dq_output[7:0]  : 8'hzz;
    assign sdram_dq[15:8] = (dq_output_enable && !dq_mask[1]) ? dq_output[15:8] : 8'hzz;
    assign init_ok = &precharged && &mode_loaded &&
                     refresh_by_chip[0] >= 2 && refresh_by_chip[1] >= 2;

    function automatic integer memory_index(
        input        chip,
        input [1:0]  bank,
        input [12:0] row,
        input [8:0]  column
    );
        reg [23:0] linear;
        begin
            linear = {row, bank, column};
            memory_index = chip * WORDS_PER_CHIP + (linear % WORDS_PER_CHIP);
        end
    endfunction

    initial begin
        refresh_by_chip[0] = 0;
        refresh_by_chip[1] = 0;
        for (i = 0; i < 2; i = i + 1) begin
            earliest_after_pre[i] = 0;
            earliest_after_ref[i] = 0;
            earliest_after_mrs[i] = 0;
        end
        for (i = 0; i < 8; i = i + 1) begin
            earliest_rw_after_act[i] = 0;
        end
        for (i = 0; i < 2*WORDS_PER_CHIP; i = i + 1)
            memory[i] = 16'hxxxx;
        for (i = 0; i < CAS_LATENCY - 1; i = i + 1) begin
            read_pipe_valid[i] = 1'b0;
            read_pipe_data[i] = 16'hxxxx;
        end
    end

    always @(posedge sdram_clk) begin
        cycle_count = cycle_count + 1;

        // Read DQM takes effect two clocks after it is sampled.
        dq_output_enable <= read_pipe_valid[CAS_LATENCY-2];
        dq_mask <= dqm_delay_1;
        dq_output <= read_pipe_data[CAS_LATENCY-2];
        dqm_delay_1 <= dqm_delay_0;
        dqm_delay_0 <= sdram_dqm;
        for (pipe_index = CAS_LATENCY - 2; pipe_index > 0; pipe_index = pipe_index - 1) begin
            read_pipe_valid[pipe_index] <= read_pipe_valid[pipe_index - 1];
            read_pipe_data[pipe_index] <= read_pipe_data[pipe_index - 1];
        end
        read_pipe_valid[0] <= 1'b0;

        bank_id = {sdram_cs, sdram_ba};

        case ({sdram_ras_n, sdram_cas_n, sdram_we_n})
            CMD_PRE: begin
                if (cycle_count < earliest_after_ref[sdram_cs] ||
                    cycle_count < earliest_after_mrs[sdram_cs]) begin
                    $display("SDRAM MODEL ERROR: PRECHARGE timing violation on chip %0d at cycle %0d",
                             sdram_cs, cycle_count);
                    $fatal(1);
                end
                if (sdram_addr[10]) begin
                    row_open[{sdram_cs, 2'b00} +: 4] <= 4'b0000;
                    precharged[sdram_cs] <= 1'b1;
                end else begin
                    row_open[bank_id] <= 1'b0;
                end
                earliest_after_pre[sdram_cs] <= cycle_count + MIN_T_RP;
            end

            CMD_REFRESH: begin
                if (|row_open[{sdram_cs, 2'b00} +: 4]) begin
                    $display("SDRAM MODEL ERROR: REFRESH with open bank on chip %0d", sdram_cs);
                    $fatal(1);
                end
                if (cycle_count < earliest_after_pre[sdram_cs] ||
                    cycle_count < earliest_after_ref[sdram_cs] ||
                    cycle_count < earliest_after_mrs[sdram_cs]) begin
                    $display("SDRAM MODEL ERROR: REFRESH timing violation on chip %0d at cycle %0d",
                             sdram_cs, cycle_count);
                    $fatal(1);
                end
                if (refresh_by_chip[sdram_cs] != 15)
                    refresh_by_chip[sdram_cs] <= refresh_by_chip[sdram_cs] + 1'b1;
                refresh_count <= refresh_count + 1'b1;
                earliest_after_ref[sdram_cs] <= cycle_count + MIN_T_RC;
            end

            CMD_MRS: begin
                if (|row_open[{sdram_cs, 2'b00} +: 4]) begin
                    $display("SDRAM MODEL ERROR: MRS with open bank on chip %0d", sdram_cs);
                    $fatal(1);
                end
                if (cycle_count < earliest_after_pre[sdram_cs] ||
                    cycle_count < earliest_after_ref[sdram_cs] ||
                    cycle_count < earliest_after_mrs[sdram_cs]) begin
                    $display("SDRAM MODEL ERROR: MRS timing violation on chip %0d at cycle %0d",
                             sdram_cs, cycle_count);
                    $fatal(1);
                end
                if (sdram_ba != 2'b00 ||
                    sdram_addr[12:10] != 3'b000 ||
                    sdram_addr[9] != 1'b1 ||
                    sdram_addr[8:7] != 2'b00 ||
                    sdram_addr[6:4] != CAS_LATENCY[2:0] ||
                    sdram_addr[3] != 1'b0 ||
                    sdram_addr[2:0] != 3'b000) begin
                    $display("SDRAM MODEL ERROR: illegal MRS value 0x%04x (ba=%b)", sdram_addr, sdram_ba);
                    $fatal(1);
                end
                mode_loaded[sdram_cs] <= 1'b1;
                earliest_after_mrs[sdram_cs] <= cycle_count + MIN_T_MRD;
            end

            CMD_ACT: begin
                if (!init_ok) begin
                    $display("SDRAM MODEL ERROR: ACTIVATE before initialization completed");
                    $fatal(1);
                end
                if (row_open[bank_id]) begin
                    $display("SDRAM MODEL ERROR: ACTIVATE on already-open bank %0d chip %0d",
                             sdram_ba, sdram_cs);
                    $fatal(1);
                end
                if (cycle_count < earliest_after_pre[sdram_cs] ||
                    cycle_count < earliest_after_ref[sdram_cs] ||
                    cycle_count < earliest_after_mrs[sdram_cs]) begin
                    $display("SDRAM MODEL ERROR: ACTIVATE timing violation on chip %0d at cycle %0d",
                             sdram_cs, cycle_count);
                    $fatal(1);
                end
                open_row[bank_id] <= sdram_addr;
                row_open[bank_id] <= 1'b1;
                earliest_rw_after_act[bank_id] <= cycle_count + MIN_T_RCD;
            end

            CMD_WRITE: begin
                if (!init_ok || !row_open[bank_id]) begin
                    $display("SDRAM MODEL ERROR: WRITE without active row");
                    $fatal(1);
                end
                if (cycle_count < earliest_rw_after_act[bank_id]) begin
                    $display("SDRAM MODEL ERROR: WRITE tRCD violation at cycle %0d", cycle_count);
                    $fatal(1);
                end
                index_value = memory_index(
                    sdram_cs, sdram_ba, open_row[bank_id], sdram_addr[8:0]
                );
                if (!sdram_dqm[0]) memory[index_value][7:0] <= sdram_dq[7:0];
                if (!sdram_dqm[1]) memory[index_value][15:8] <= sdram_dq[15:8];
                write_burst_count <= write_burst_count + 1'b1;
                if (sdram_addr[10]) begin
                    row_open[bank_id] <= 1'b0;
                    earliest_after_pre[sdram_cs] <= cycle_count + MIN_T_WR + MIN_T_RP;
                end
            end

            CMD_READ: begin
                if (!init_ok || !row_open[bank_id]) begin
                    $display("SDRAM MODEL ERROR: READ without active row");
                    $fatal(1);
                end
                if (cycle_count < earliest_rw_after_act[bank_id]) begin
                    $display("SDRAM MODEL ERROR: READ tRCD violation at cycle %0d", cycle_count);
                    $fatal(1);
                end
                index_value = memory_index(
                    sdram_cs, sdram_ba, open_row[bank_id], sdram_addr[8:0]
                );
                read_pipe_valid[0] <= 1'b1;
                read_pipe_data[0] <= memory[index_value];
                read_burst_count <= read_burst_count + 1'b1;
                if (sdram_addr[10]) begin
                    row_open[bank_id] <= 1'b0;
                    earliest_after_pre[sdram_cs] <= cycle_count + MIN_T_RP;
                end
            end

            default: begin end
        endcase
    end
endmodule
