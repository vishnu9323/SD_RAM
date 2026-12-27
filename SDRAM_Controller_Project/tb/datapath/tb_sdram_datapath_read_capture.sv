`timescale 1ns/1ps

import sdram_pkg::*;

module tb_sdram_datapath_read_capture;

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
    logic model_drive = 1'b0;
    logic [SDRAM_DATA_WIDTH-1:0] model_dq = '0;
    tri [SDRAM_DATA_WIDTH-1:0] sdram_dq;
    integer checks = 0;

    always #5 clk = ~clk;

    assign sdram_dq = dp_dq_oe
        ? dp_dq_out
        : {SDRAM_DATA_WIDTH{1'bz}};
    assign sdram_dq = model_drive
        ? model_dq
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
        .write_command_valid(1'b0),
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

    task automatic check_read_interface;
        begin
            check(!dp_dq_oe, "READ capture never drives the bidirectional DQ bus");
            check(!dp_write_burst_complete,
                  "READ capture never emits a WRITE accounting event");
            check(dp_dqm == '0, "READ capture leaves DQM unmasked");
        end
    endtask

    initial begin
        repeat (2) @(posedge clk);
        #1;
        reset_n = 1'b1;
        check(dp_desc_ready && !descriptor_busy,
              "descriptor slot is free after reset");

        @(negedge clk);
        dp_desc_valid = 1'b1;
        dp_desc_write = 1'b0;
        dp_desc_bank = 2'b10;
        dp_desc_column = 9'h012;
        @(posedge clk);
        #1;
        check(descriptor_busy && !descriptor_write &&
              descriptor_bank == 2'b10 && descriptor_column == 9'h012,
              "descriptor stores the READ operation and address");

        @(negedge clk);
        dp_desc_valid = 1'b0;
        dp_column_fire = 1'b1;
        @(posedge clk);
        #1;
        dp_column_fire = 1'b0;
        check(!dp_done && dp_read_data == '0,
              "accepted READ starts CL2 wait without early data or completion");
        check_read_interface();

        @(posedge clk);
        #1;
        check(!dp_done && dp_read_data == '0,
              "no DQ beat is captured on the READ edge or n+1");
        check_read_interface();

        @(negedge clk);
        model_drive = 1'b1;
        model_dq = 16'h1122;
        @(posedge clk);
        #1;
        check(dp_read_data == 64'h0000_0000_0000_1122,
              "beat 0 is captured on n+2 into the least-significant lane");
        check(!dp_done, "READ remains active after the first capture");
        check_read_interface();

        @(negedge clk);
        model_dq = 16'h3344;
        @(posedge clk);
        #1;
        check(dp_read_data == 64'h0000_0000_3344_1122,
              "beat 1 is captured on n+3");
        check(!dp_done, "READ remains active after the second capture");
        check_read_interface();

        @(negedge clk);
        model_dq = 16'h5566;
        @(posedge clk);
        #1;
        check(dp_read_data == 64'h0000_5566_3344_1122,
              "beat 2 is captured on n+4");
        check(!dp_done, "READ remains active after the third capture");
        check_read_interface();

        @(negedge clk);
        model_dq = 16'h7788;
        @(posedge clk);
        #1;
        check(dp_read_data == 64'h7788_5566_3344_1122,
              "beat 3 is captured on n+5 in the most-significant lane");
        check(dp_done, "dp_done asserts after the fourth READ capture");
        check_read_interface();

        @(negedge clk);
        model_dq = 16'hCAFE;
        @(posedge clk);
        #1;
        check(!dp_done && !descriptor_busy && dp_desc_ready,
              "descriptor releases when the scheduler samples dp_done at n+6");
        check(dp_read_data == 64'h7788_5566_3344_1122,
              "captured READ result remains stable through completion sampling");
        check_read_interface();
        check(sdram_dq === 16'hCAFE,
              "SDRAM model remains the sole DQ driver during READ capture");

        $display("PASS: Phase 7.2.3 READ capture tests completed: %0d checks",
                 checks);
        $finish;
    end

    initial begin
        $dumpfile("sim/waveforms/phase7_2_3_read.vcd");
        $dumpvars(0, tb_sdram_datapath_read_capture);
    end

endmodule
