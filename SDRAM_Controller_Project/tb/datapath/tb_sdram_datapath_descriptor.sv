`timescale 1ns/1ps

import sdram_pkg::*;

module tb_sdram_datapath_descriptor;
    logic clk = 1'b0;
    logic reset_n = 1'b0;
    logic dp_desc_valid = 1'b0;
    logic dp_desc_ready;
    logic dp_desc_write = 1'b0;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_desc_bank = '0;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] dp_desc_column = '0;
    logic [HOST_WRITE_DATA_WIDTH-1:0] dp_desc_write_data = '0;
    logic [HOST_WRITE_STROBE_WIDTH-1:0] dp_desc_write_strobe = '0;
    logic dp_busy;
    logic dp_stored_write;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_stored_bank;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] dp_stored_column;
    logic [HOST_WRITE_DATA_WIDTH-1:0] dp_stored_write_data;
    logic [HOST_WRITE_STROBE_WIDTH-1:0] dp_stored_write_strobe;
    logic release_valid = 1'b0;
    logic dp_cancel = 1'b0;
    logic dp_column_fire = 1'b0;
    logic dp_cancel_accepted;
    logic dp_cancel_rejected;

    integer check_count = 0;

    sdram_datapath_descriptor dut (
        .clk(clk),
        .reset_n(reset_n),
        .dp_desc_valid(dp_desc_valid),
        .dp_desc_ready(dp_desc_ready),
        .dp_desc_write(dp_desc_write),
        .dp_desc_bank(dp_desc_bank),
        .dp_desc_column(dp_desc_column),
        .dp_desc_write_data(dp_desc_write_data),
        .dp_desc_write_strobe(dp_desc_write_strobe),
        .dp_busy(dp_busy),
        .dp_stored_write(dp_stored_write),
        .dp_stored_bank(dp_stored_bank),
        .dp_stored_column(dp_stored_column),
        .dp_stored_write_data(dp_stored_write_data),
        .dp_stored_write_strobe(dp_stored_write_strobe),
        .dp_cancel(dp_cancel),
        .dp_column_fire(dp_column_fire),
        .dp_cancel_accepted(dp_cancel_accepted),
        .dp_cancel_rejected(dp_cancel_rejected),
        .release_valid(release_valid)
    );

    always #5 clk = ~clk;

    task automatic check(input logic condition, input string message);
        begin
            check_count = check_count + 1;
            if (!condition) begin
                $display("FAIL: %s", message);
                $fatal(1);
            end
        end
    endtask

    initial begin
        repeat (2) @(posedge clk);
        #1;
        check(!dp_busy && dp_desc_ready,
              "reset quiescent state must be busy=0 and ready=1");

        @(negedge clk);
        reset_n = 1'b1;
        dp_desc_valid = 1'b1;
        dp_desc_write = 1'b1;
        dp_desc_bank = 2'b10;
        dp_desc_column = 9'h124;
        dp_desc_write_data = 64'h0123_4567_89AB_CDEF;
        dp_desc_write_strobe = 8'hA5;

        @(posedge clk);
        #1;
        check(dp_busy && !dp_desc_ready,
              "descriptor handshake must accept exactly one descriptor");
        check(dp_stored_write && dp_stored_bank == 2'b10 &&
              dp_stored_column == 9'h124,
              "accepted descriptor direction, bank, and column remain stored");
        check(dp_stored_write_data == 64'h0123_4567_89AB_CDEF &&
              dp_stored_write_strobe == 8'hA5,
              "accepted descriptor payload and strobe remain stored");

        @(negedge clk);
        dp_desc_write = 1'b0;
        dp_desc_bank = 2'b01;
        dp_desc_column = 9'h004;
        dp_desc_write_data = 64'hFFFF_EEEE_DDDD_CCCC;
        dp_desc_write_strobe = 8'h5A;

        repeat (3) begin
            @(posedge clk);
            #1;
            check(!dp_desc_ready && dp_busy,
                  "descriptor backpressure must keep the slot busy and not ready");
            check(dp_stored_write && dp_stored_bank == 2'b10 &&
                  dp_stored_column == 9'h124,
                  "stored direction, bank, and column must remain stable");
            check(dp_stored_write_data == 64'h0123_4567_89AB_CDEF &&
                  dp_stored_write_strobe == 8'hA5,
                  "stored payload and strobe must remain stable under stall");
        end

        @(negedge clk);
        dp_desc_valid = 1'b0;
        release_valid = 1'b1;
        @(posedge clk);
        #1;
        check(!dp_busy && dp_desc_ready,
              "release clears a completed/canceled descriptor slot");

        @(negedge clk);
        release_valid = 1'b0;
        dp_desc_valid = 1'b1;
        dp_desc_write = 1'b0;
        dp_desc_bank = 2'b11;
        dp_desc_column = 9'h1FC;
        dp_desc_write_data = 64'h1111_2222_3333_4444;
        dp_desc_write_strobe = 8'h00;
        @(posedge clk);
        #1;
        check(dp_busy && !dp_stored_write &&
              dp_stored_bank == 2'b11 && dp_stored_column == 9'h1FC,
              "a READ descriptor is accepted normally after slot release");
        check(dp_stored_write_data == 64'h1111_2222_3333_4444 &&
              dp_stored_write_strobe == 8'h00,
              "READ descriptor data fields are still stored exactly");

        @(negedge clk);
        dp_desc_valid = 1'b1;
        dp_desc_bank = 2'b00;
        dp_desc_column = 9'h000;
        dp_desc_write_data = 64'hDEAD_BEEF_DEAD_BEEF;
        dp_desc_write_strobe = 8'hFF;
        repeat (2) begin
            @(posedge clk);
            #1;
            check(!dp_desc_ready && dp_busy,
                  "no second descriptor may be accepted while busy");
        end

        @(negedge clk);
        dp_desc_valid = 1'b0;
        release_valid = 1'b1;
        @(posedge clk);
        #1;

        @(negedge clk);
        release_valid = 1'b0;
        dp_desc_valid = 1'b1;
        dp_desc_write = 1'b0;
        dp_desc_bank = 2'b01;
        dp_desc_column = 9'h008;
        dp_desc_write_data = 64'hCAFE_BABE_CAFE_BABE;
        dp_desc_write_strobe = 8'hFF;
        @(posedge clk);
        #1;
        check(dp_busy && dp_desc_ready == 1'b0,
              "descriptor is armed before pre-command cancellation");

        @(negedge clk);
        dp_desc_valid = 1'b0;
        dp_cancel = 1'b1;
        @(posedge clk);
        #1;
        check(!dp_busy && dp_desc_ready,
              "pre-column cancellation clears the descriptor without done");
        check(!dp_cancel_rejected,
              "legal pre-column cancellation must not be rejected");

        @(negedge clk);
        dp_cancel = 1'b0;
        dp_desc_valid = 1'b1;
        dp_desc_write = 1'b1;
        dp_desc_bank = 2'b10;
        dp_desc_column = 9'h00C;
        dp_desc_write_data = 64'h1020_3040_5060_7080;
        dp_desc_write_strobe = 8'hC3;
        @(posedge clk);
        #1;
        check(dp_busy && dp_stored_bank == 2'b10 &&
              dp_stored_column == 9'h00C,
              "descriptor is reoffered normally after cancellation");

        @(negedge clk);
        dp_desc_valid = 1'b0;
        dp_column_fire = 1'b1;
        @(posedge clk);
        #1;
        check(dp_busy,
              "column fire leaves the descriptor busy for the active operation");
        @(negedge clk);
        dp_column_fire = 1'b0;
        dp_cancel = 1'b1;
        @(posedge clk);
        #1;
        check(dp_cancel_rejected && dp_busy && !dp_cancel_accepted,
              "cancellation after dp_column_fire is rejected");

        @(negedge clk);
        dp_cancel = 1'b0;
        release_valid = 1'b1;
        @(posedge clk);
        #1;
        check(!dp_busy && dp_desc_ready,
              "completion or release clears the fired descriptor");

        @(negedge clk);
        reset_n = 1'b0;
        @(posedge clk);
        #1;
        check(!dp_busy && dp_desc_ready,
              "reset while quiescent clears busy and restores ready");

        $display("PASS: Phase 7.1.2 descriptor cancellation tests completed: %0d checks",
                 check_count);
        $finish;
    end

    initial begin
        #100000;
        $display("FAIL: Phase 7.1.1 descriptor test timeout");
        $fatal(1);
    end

    initial begin
        $dumpfile("sim/waveforms/phase7_1_1_descriptor.vcd");
        $dumpvars(0, tb_sdram_datapath_descriptor);
    end

endmodule
