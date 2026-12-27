`timescale 1ns/1ps

import sdram_pkg::*;

module tb_phase7_2_1_dq_interface;

    logic reset_n = 1'b0;
    logic model_oe = 1'b0;
    logic [SDRAM_DATA_WIDTH-1:0] model_dq_out = '0;
    tri [SDRAM_DATA_WIDTH-1:0] sdram_dq;
    integer checks = 0;

    assign sdram_dq = model_oe
        ? model_dq_out
        : {SDRAM_DATA_WIDTH{1'bz}};

    sdram_controller_top dut (
        .reset_n(reset_n),
        .sdram_dq(sdram_dq)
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

    task set_controller_drive(
        input logic enable,
        input logic [SDRAM_DATA_WIDTH-1:0] value
    );
        begin
            force dut.dp_dq_oe = enable;
            force dut.dp_dq_out = value;
            #1;
        end
    endtask

    initial begin
        #1;
        check(sdram_dq === {SDRAM_DATA_WIDTH{1'bz}},
              "reset releases the controller DQ output");
        check(dut.dp_dq_in === {SDRAM_DATA_WIDTH{1'bz}},
              "DQ input path observes a released bus");

        reset_n = 1'b1;
        model_oe = 1'b1;
        model_dq_out = 16'h96A5;
        #1;
        check(sdram_dq === 16'h96A5,
              "SDRAM model drives the bus while controller OE is low");
        check(dut.dp_dq_in === 16'h96A5,
              "controller DQ input follows SDRAM-driven data");

        model_oe = 1'b0;
        set_controller_drive(1'b1, 16'h5AA5);
        check(sdram_dq === 16'h5AA5,
              "controller drives DQ when its output enable is asserted");
        check(dut.dp_dq_in === 16'h5AA5,
              "controller input path reflects the resolved physical bus");

        set_controller_drive(1'b0, 16'h5AA5);
        check(sdram_dq === {SDRAM_DATA_WIDTH{1'bz}},
              "controller releases DQ when output enable is deasserted");
        check(dut.dp_dq_in === {SDRAM_DATA_WIDTH{1'bz}},
              "idle DQ input remains high impedance without a bus driver");

        set_controller_drive(1'b1, 16'h0000);
        model_oe = 1'b1;
        model_dq_out = 16'hFFFF;
        #1;
        check(sdram_dq === {SDRAM_DATA_WIDTH{1'bx}},
              "opposing simultaneous drivers resolve to detectable contention");

        model_oe = 1'b0;
        #1;
        check(sdram_dq === 16'h0000,
              "controller data is valid again after the SDRAM model releases DQ");

        reset_n = 1'b0;
        #1;
        check(sdram_dq === {SDRAM_DATA_WIDTH{1'bz}},
              "reset asynchronously releases DQ even if datapath OE is asserted");
        check(dut.dp_dq_in === {SDRAM_DATA_WIDTH{1'bz}},
              "reset leaves the DQ input path connected to the released bus");

        release dut.dp_dq_oe;
        release dut.dp_dq_out;
        check(sdram_dq === {SDRAM_DATA_WIDTH{1'bz}},
              "integrated datapath releases DQ when its burst is idle");

        $display("PASS: Phase 7.2.1 DQ interface tests completed: %0d checks",
                 checks);
        $finish;
    end

    initial begin
        $dumpfile("sim/waveforms/phase7_2_1_dq.vcd");
        $dumpvars(0, tb_phase7_2_1_dq_interface);
    end

endmodule
