`timescale 1ns/1ps

import sdram_pkg::*;

module tb_sdram_datapath_write_serializer;

    logic clk = 1'b0;
    logic reset_n = 1'b0;
    logic dp_desc_valid = 1'b0;
    logic dp_desc_write = 1'b0;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_desc_bank = '0;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] dp_desc_column = '0;
    logic [HOST_WRITE_DATA_WIDTH-1:0] dp_desc_write_data = '0;
    logic [HOST_WRITE_STROBE_WIDTH-1:0] dp_desc_write_strobe = '0;
    logic dp_cancel = 1'b0;
    logic dp_column_fire = 1'b0;
    logic write_command_valid = 1'b0;

    logic dp_desc_ready;
    logic descriptor_busy;
    logic descriptor_write;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] descriptor_bank;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] descriptor_column;
    logic [HOST_WRITE_DATA_WIDTH-1:0] descriptor_write_data;
    logic [HOST_WRITE_STROBE_WIDTH-1:0] descriptor_write_strobe;
    logic dp_cancel_accepted;
    logic dp_cancel_rejected;
    logic [SDRAM_DATA_WIDTH-1:0] dp_dq_out;
    logic dp_dq_oe;
    logic [SDRAM_DQM_WIDTH-1:0] dp_dqm;
    logic dp_write_burst_complete;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_write_burst_bank;
    logic [HOST_READ_DATA_WIDTH-1:0] dp_read_data;
    logic dp_done;
    tri [SDRAM_DATA_WIDTH-1:0] sdram_dq;
    integer checks = 0;
    integer burst_event_count = 0;
    integer sampled_beat_count = 0;

    localparam logic [HOST_WRITE_DATA_WIDTH-1:0] TEST_PAYLOAD =
        64'hD4C3_B2A1_5A69_7E80;

    always #5 clk = ~clk;

    assign sdram_dq = dp_dq_oe
        ? dp_dq_out
        : {SDRAM_DATA_WIDTH{1'bz}};

    sdram_datapath_descriptor descriptor_slot (
        .clk(clk),
        .reset_n(reset_n),
        .dp_desc_valid(dp_desc_valid),
        .dp_desc_ready(dp_desc_ready),
        .dp_desc_write(dp_desc_write),
        .dp_desc_bank(dp_desc_bank),
        .dp_desc_column(dp_desc_column),
        .dp_desc_write_data(dp_desc_write_data),
        .dp_desc_write_strobe(dp_desc_write_strobe),
        .dp_busy(descriptor_busy),
        .dp_stored_write(descriptor_write),
        .dp_stored_bank(descriptor_bank),
        .dp_stored_column(descriptor_column),
        .dp_stored_write_data(descriptor_write_data),
        .dp_stored_write_strobe(descriptor_write_strobe),
        .dp_cancel(dp_cancel),
        .dp_column_fire(dp_column_fire),
        .dp_cancel_accepted(dp_cancel_accepted),
        .dp_cancel_rejected(dp_cancel_rejected),
        .release_valid(dp_done)
    );

    sdram_datapath datapath (
        .clk(clk),
        .reset_n(reset_n),
        .descriptor_busy(descriptor_busy),
        .descriptor_write(descriptor_write),
        .descriptor_bank(descriptor_bank),
        .descriptor_write_data(descriptor_write_data),
        .descriptor_write_strobe(descriptor_write_strobe),
        .dp_dq_in(sdram_dq),
        .write_command_valid(write_command_valid),
        .dp_column_fire(dp_column_fire),
        .dp_dq_out(dp_dq_out),
        .dp_dq_oe(dp_dq_oe),
        .dp_dqm(dp_dqm),
        .dp_write_burst_complete(dp_write_burst_complete),
        .dp_write_burst_bank(dp_write_burst_bank),
        .dp_read_data(dp_read_data),
        .dp_done(dp_done)
    );

    task automatic check(input logic condition, input string message);
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                $display("FAIL: %s", message);
                $fatal(1);
            end
        end
    endtask

    function automatic logic [1:0] expected_mask(
        input logic [HOST_WRITE_STROBE_WIDTH-1:0] strobe,
        input integer beat
    );
        expected_mask = ~strobe[beat*SDRAM_DQM_WIDTH +: SDRAM_DQM_WIDTH];
    endfunction

    task automatic check_beat(
        input integer beat,
        input logic [HOST_WRITE_DATA_WIDTH-1:0] payload,
        input logic [HOST_WRITE_STROBE_WIDTH-1:0] strobe
    );
        logic [SDRAM_DATA_WIDTH-1:0] expected_data;
        begin
            expected_data =
                payload[beat*SDRAM_DATA_WIDTH +: SDRAM_DATA_WIDTH];
            check(dp_dq_oe, "controller OE stays enabled for a WRITE beat");
            check(sdram_dq === expected_data,
                  "WRITE beat appears on DQ in low-beat-first order");
            check(dp_dqm === expected_mask(strobe, beat),
                  "DQM matches the active-high host byte enables");
        end
    endtask

    task automatic run_write_transaction(
        input logic [HOST_WRITE_DATA_WIDTH-1:0] payload,
        input logic [HOST_WRITE_STROBE_WIDTH-1:0] strobe,
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] bank
    );
        integer sample_start;
        integer burst_start;
        begin
            sample_start = sampled_beat_count;
            burst_start = burst_event_count;
            check(dp_desc_ready && !descriptor_busy,
                  "descriptor slot is free before a WRITE request");

            @(negedge clk);
            dp_desc_valid = 1'b1;
            dp_desc_write = 1'b1;
            dp_desc_bank = bank;
            dp_desc_column = 9'h008;
            dp_desc_write_data = payload;
            dp_desc_write_strobe = strobe;

            @(posedge clk);
            #1;
            check(descriptor_busy && !dp_desc_ready,
                  "descriptor handshake stores one WRITE operation");
            check(descriptor_write && descriptor_bank === bank &&
                  descriptor_write_data === payload &&
                  descriptor_write_strobe === strobe,
                  "descriptor retains payload, bank, and byte enables");

            @(negedge clk);
            dp_desc_valid = 1'b0;
            write_command_valid = 1'b1;
            #1;
            check_beat(0, payload, strobe);
            check(!dp_done && !dp_write_burst_complete,
                  "presenting a WRITE command does not start or complete a burst");

            repeat (2) begin
                @(posedge clk);
                #1;
                check_beat(0, payload, strobe);
                check(!dp_done && !dp_write_burst_complete,
                      "command backpressure holds beat 0 without advancing");
            end

            @(negedge clk);
            dp_column_fire = 1'b1;
            #1;
            check_beat(0, payload, strobe);
            @(posedge clk);
            sampled_beat_count = sampled_beat_count + 1;
            #1;
            dp_column_fire = 1'b0;
            write_command_valid = 1'b0;
            check_beat(1, payload, strobe);
            check(!dp_done && !dp_write_burst_complete,
                  "beat 0 acceptance advances to beat 1 without early completion");

            @(posedge clk);
            sampled_beat_count = sampled_beat_count + 1;
            #1;
            check_beat(2, payload, strobe);
            check(!dp_done && !dp_write_burst_complete,
                  "beat 1 advances to beat 2");

            @(posedge clk);
            sampled_beat_count = sampled_beat_count + 1;
            #1;
            check_beat(3, payload, strobe);
            check(!dp_done && dp_write_burst_complete,
                  "fourth beat presents the single Phase 5 completion event");
            check(dp_write_burst_bank === bank,
                  "write-burst completion identifies the descriptor bank");

            @(posedge clk);
            if (dp_write_burst_complete)
                burst_event_count = burst_event_count + 1;
            sampled_beat_count = sampled_beat_count + 1;
            #1;
            check(dp_done && dp_dq_oe,
                  "dp_done follows beat 3 while DQ remains driven for hold time");
            check(sdram_dq === payload[63:48],
                  "beat 3 remains stable after its sampling edge");
            check(!dp_write_burst_complete,
                  "write-burst completion is one cycle wide");
            check(sampled_beat_count - sample_start == SDRAM_BURST_LENGTH,
                  "exactly four WRITE beats were sampled");
            check(burst_event_count - burst_start == 1,
                  "exactly one write-burst completion was sampled");

            @(posedge clk);
            #1;
            check(!dp_done && !descriptor_busy && dp_desc_ready,
                  "descriptor releases after the scheduler's completion sample");
            check(!dp_dq_oe &&
                  sdram_dq === {SDRAM_DATA_WIDTH{1'bz}},
                  "DQ is released after the final beat hold interval");
        end
    endtask

    initial begin
        repeat (2) @(posedge clk);
        #1;
        reset_n = 1'b1;

        check(!dp_dq_oe &&
              sdram_dq === {SDRAM_DATA_WIDTH{1'bz}},
              "quiescent datapath releases DQ");

        run_write_transaction(TEST_PAYLOAD, 8'hFF, 2'b00);
        run_write_transaction(TEST_PAYLOAD, 8'h00, 2'b01);
        run_write_transaction(TEST_PAYLOAD, 8'h01, 2'b10);
        run_write_transaction(TEST_PAYLOAD, 8'h02, 2'b11);
        run_write_transaction(TEST_PAYLOAD, 8'hA5, 2'b00);

        $display("PASS: Phase 7.2.2 WRITE serializer tests completed: %0d checks",
                 checks);
        $finish;
    end

    initial begin
        $dumpfile("sim/waveforms/phase7_2_2_write.vcd");
        $dumpvars(0, tb_sdram_datapath_write_serializer);
    end

endmodule
