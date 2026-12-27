`timescale 1ns/1ps

import sdram_pkg::*;

module tb_sdram_datapath_command_matching;
    logic candidate_valid;
    logic descriptor_valid;
    logic descriptor_write;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] descriptor_bank;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] descriptor_column;
    logic [3:0] command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] command_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] command_address;
    logic command_ready;
    logic command_match;
    logic command_mismatch;
    logic column_fire;

    integer check_count = 0;

    sdram_datapath_command_guard dut (
        .candidate_valid(candidate_valid),
        .command_ready(command_ready),
        .descriptor_valid(descriptor_valid),
        .descriptor_write(descriptor_write),
        .descriptor_bank(descriptor_bank),
        .descriptor_column(descriptor_column),
        .command(command),
        .command_bank(command_bank),
        .command_address(command_address),
        .command_match(command_match),
        .command_mismatch(command_mismatch),
        .column_fire(column_fire)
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

    task automatic set_descriptor(
        input logic write,
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] bank,
        input logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] column
    );
        begin
            descriptor_valid = 1'b1;
            descriptor_write = write;
            descriptor_bank = bank;
            descriptor_column = column;
        end
    endtask

    task automatic set_command(
        input sdram_command_t command_code,
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] bank,
        input logic [SDRAM_ADDR_PIN_WIDTH-1:0] address
    );
        begin
            candidate_valid = 1'b1;
            command_ready = 1'b1;
            command = command_code;
            command_bank = bank;
            command_address = address;
            #1;
        end
    endtask

    initial begin
        candidate_valid = 1'b0;
        descriptor_valid = 1'b0;
        descriptor_write = 1'b0;
        descriptor_bank = '0;
        descriptor_column = '0;
        command = COMMAND_NOP;
        command_bank = '0;
        command_address = '0;
        command_ready = 1'b0;
        #1;

        set_descriptor(1'b0, 2'b01, 9'h008);
        set_command(COMMAND_READ, 2'b01, 13'h008);
        check(command_match && !command_mismatch,
              "matching READ direction, bank, and column generate a match");
        check(column_fire,
              "matching accepted READ command generates one column-fire event");

        set_descriptor(1'b1, 2'b10, 9'h014);
        set_command(COMMAND_WRITE, 2'b10, 13'h014);
        check(command_match && !command_mismatch,
              "matching WRITE direction, bank, and column generate a match");
        check(column_fire,
              "matching accepted WRITE command generates one column-fire event");

        command_ready = 1'b0;
        #1;
        check(!column_fire,
              "matching command with cmd_ready low produces no column fire");

        set_descriptor(1'b0, 2'b01, 9'h008);
        set_command(COMMAND_WRITE, 2'b01, 13'h008);
        check(!command_match && command_mismatch,
              "wrong direction must mismatch");

        set_descriptor(1'b1, 2'b10, 9'h014);
        set_command(COMMAND_READ, 2'b10, 13'h014);
        check(!command_match && command_mismatch,
              "WRITE descriptor must not consume READ command");

        set_descriptor(1'b1, 2'b10, 9'h014);
        set_command(COMMAND_WRITE, 2'b01, 13'h014);
        check(!command_match && command_mismatch,
              "wrong bank must mismatch");

        set_descriptor(1'b0, 2'b01, 9'h008);
        set_command(COMMAND_READ, 2'b01, 13'h00C);
        check(!command_match && command_mismatch,
              "wrong column must mismatch");

        set_descriptor(1'b1, 2'b11, 9'h004);
        candidate_valid = 1'b0;
        set_command(COMMAND_WRITE, 2'b11, 13'h004);
        candidate_valid = 1'b0;
        #1;
        check(!command_match && !command_mismatch,
              "command without a candidate must not generate match or mismatch");

        set_descriptor(1'b0, 2'b00, 9'h010);
        candidate_valid = 1'b1;
        descriptor_valid = 1'b0;
        #1;
        check(!command_match && command_mismatch,
              "command without a descriptor must be reported as mismatch");

        descriptor_valid = 1'b1;
        set_command(COMMAND_ACTIVE, 2'b00, 13'h010);
        check(!command_match && command_mismatch,
              "non-column ACTIVE command must mismatch a column candidate");

        set_descriptor(1'b1, 2'b10, 9'h018);
        set_command(COMMAND_WRITE, 2'b10, 13'h418);
        check(!command_match && command_mismatch,
              "address bits above the column field must not be ignored");

        set_descriptor(1'b0, 2'b01, 9'h008);
        set_command(COMMAND_READ, 2'b01, 13'h008);
        check(command_match && !command_mismatch,
              "a single matching command remains one match event");
        candidate_valid = 1'b0;
        #1;
        check(!command_match && !command_mismatch,
              "removing command candidate drops match immediately");

        $display("PASS: Phase 7.1.3 column command matching tests completed: %0d checks",
                 check_count);
        $finish;
    end

    initial begin
        #100000;
        $display("FAIL: Phase 7.1.3 matching test timeout");
        $fatal(1);
    end

    initial begin
        $dumpfile("sim/waveforms/phase7_1_3_matching.vcd");
        $dumpvars(0, tb_sdram_datapath_command_matching);
    end

endmodule
