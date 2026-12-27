`timescale 1ns/1ps

module tb_sdram_datapath_completion_guard;
    logic dp_done;
    logic transfer_active;
    logic column_fire_seen;
    logic completion_seen;
    logic completion_valid;
    logic illegal_done;
    logic duplicate_done;
    integer check_count = 0;

    sdram_datapath_completion_guard dut (
        .dp_done(dp_done),
        .transfer_active(transfer_active),
        .column_fire_seen(column_fire_seen),
        .completion_seen(completion_seen),
        .completion_valid(completion_valid),
        .illegal_done(illegal_done),
        .duplicate_done(duplicate_done)
    );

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
        dp_done = 1'b0;
        transfer_active = 1'b0;
        column_fire_seen = 1'b0;
        completion_seen = 1'b0;
        #1;

        check(!completion_valid && !illegal_done && !duplicate_done,
              "idle completion guard remains quiet");

        dp_done = 1'b1;
        #1;
        check(illegal_done && !completion_valid && !duplicate_done,
              "dp_done before a valid column fire is illegal");

        dp_done = 1'b0;
        transfer_active = 1'b1;
        column_fire_seen = 1'b0;
        #1;
        dp_done = 1'b1;
        #1;
        check(illegal_done && !completion_valid,
              "dp_done without column-fire evidence is illegal");

        dp_done = 1'b0;
        transfer_active = 1'b1;
        column_fire_seen = 1'b1;
        completion_seen = 1'b0;
        #1;
        dp_done = 1'b1;
        #1;
        check(completion_valid && !illegal_done && !duplicate_done,
              "first dp_done after column fire is accepted exactly once");

        dp_done = 1'b1;
        completion_seen = 1'b1;
        #1;
        check(duplicate_done && !illegal_done && !completion_valid,
              "duplicate dp_done is detected");

        dp_done = 1'b0;
        transfer_active = 1'b0;
        column_fire_seen = 1'b1;
        completion_seen = 1'b1;
        #1;
        check(!illegal_done && !duplicate_done && !completion_valid,
              "duplicate/illegal guard remains quiet after done drops");

        dp_done = 1'b1;
        transfer_active = 1'b0;
        completion_seen = 1'b0;
        column_fire_seen = 1'b1;
        #1;
        check(illegal_done && !completion_valid,
              "dp_done outside a live transfer is illegal");

        dp_done = 1'b0;
        transfer_active = 1'b1;
        column_fire_seen = 1'b1;
        completion_seen = 1'b0;
        dp_done = 1'b1;
        #1;
        check(completion_valid,
              "one valid completion pulse is produced");

        $display("PASS: Phase 7.1.4 completion guard tests completed: %0d checks",
                 check_count);
        $finish;
    end

    initial begin
        #100000;
        $display("FAIL: Phase 7.1.4 completion test timeout");
        $fatal(1);
    end

    initial begin
        $dumpfile("sim/waveforms/phase7_1_4_completion.vcd");
        $dumpvars(0, tb_sdram_datapath_completion_guard);
    end
endmodule
