`timescale 1ns/1ps

import sdram_pkg::*;

module tb_sdram_command_output_stage;
    logic clk = 1'b0;
    logic reset_n;
    logic cke_in;
    logic cmd_valid;
    logic cmd_ready;
    logic [3:0] cmd_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] cmd_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] cmd_address;
    logic [1:0] dqm_in;
    logic cmd_accepted;
    logic sdram_clk;
    logic sdram_cke;
    logic sdram_cs_n;
    logic sdram_ras_n;
    logic sdram_cas_n;
    logic sdram_we_n;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] sdram_ba;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] sdram_a;
    logic [1:0] sdram_dqm;
    integer check_count = 0;
    integer accepted_count = 0;
    integer saved_count;

    always #5 clk = ~clk;
    always @(posedge clk)
        if (cmd_accepted)
            accepted_count <= accepted_count + 1;

    sdram_command_output_stage dut (
        .clk(clk), .reset_n(reset_n), .cke_in(cke_in),
        .cmd_valid(cmd_valid), .cmd_ready(cmd_ready), .cmd_command(cmd_command),
        .cmd_bank(cmd_bank), .cmd_address(cmd_address), .dqm_in(dqm_in),
        .cmd_accepted(cmd_accepted), .sdram_clk(sdram_clk), .sdram_cke(sdram_cke),
        .sdram_cs_n(sdram_cs_n), .sdram_ras_n(sdram_ras_n),
        .sdram_cas_n(sdram_cas_n), .sdram_we_n(sdram_we_n),
        .sdram_ba(sdram_ba), .sdram_a(sdram_a), .sdram_dqm(sdram_dqm)
    );

    task automatic check(input logic condition, input string message);
        begin
            check_count = check_count + 1;
            if (!condition) begin
                $display("FAIL: %s command=%b", message, cmd_command);
                $fatal(1);
            end
        end
    endtask

    task automatic issue_and_check(input sdram_command_t command,
                                   input logic [3:0] expected_controls,
                                   input logic [SDRAM_BANK_ADDR_WIDTH-1:0] expected_bank,
                                   input logic [SDRAM_ADDR_PIN_WIDTH-1:0] expected_address);
        begin
            @(negedge clk);
            reset_n = 1'b1;
            cke_in = 1'b1;
            cmd_valid = 1'b1;
            cmd_command = command;
            cmd_bank = expected_bank;
            cmd_address = expected_address;
            dqm_in = 2'b01;
            #1;
            check(cmd_ready, "valid command must be accepted while reset is released and CKE is high");
            check(cmd_accepted, "accepted command indication must match valid/ready");
            check({sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_we_n} == expected_controls,
                  "Micron command truth-table control mapping mismatch");
            check(sdram_ba == expected_bank, "BA mapping mismatch");
            check(sdram_a == expected_address, "address mapping mismatch");
            check(sdram_dqm == 2'b01, "DQM must pass through while CKE is active");
            check(sdram_cke, "physical CKE must follow active CKE");
            check(sdram_clk == clk, "physical CLK must follow controller clock");
            saved_count = accepted_count;
            @(posedge clk);
            #1;
            check(accepted_count == saved_count + 1,
                  "one command handshake must produce exactly one issue event");
            @(negedge clk);
            cmd_valid = 1'b0;
            #1;
            check(!cmd_accepted, "accepted command must not repeat after valid is removed");
        end
    endtask

    initial begin
        reset_n = 1'b0;
        cke_in = 1'b0;
        cmd_valid = 1'b0;
        cmd_command = COMMAND_NOP;
        cmd_bank = '0;
        cmd_address = '0;
        dqm_in = '0;
        #1;
        check(!cmd_ready && !cmd_accepted, "reset must suppress command acceptance");
        check(!sdram_cke, "reset must drive CKE low");
        check({sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_we_n} == 4'b1111,
              "reset must select COMMAND INHIBIT");
        check(sdram_dqm == 2'b11, "reset must mask both DQM lanes");

        issue_and_check(COMMAND_INHIBIT,      4'b1111, 2'b00, 13'h0000);
        issue_and_check(COMMAND_NOP,           4'b0111, 2'b00, 13'h0000);
        issue_and_check(COMMAND_ACTIVE,        4'b0011, 2'b01, 13'h0123);
        issue_and_check(COMMAND_READ,          4'b0101, 2'b10, 13'h0405);
        issue_and_check(COMMAND_WRITE,         4'b0100, 2'b11, 13'h0207);
        issue_and_check(COMMAND_BURST_TERM,    4'b0110, 2'b00, 13'h0000);
        issue_and_check(COMMAND_PRECHARGE,     4'b0010, 2'b01, 13'h0400);
        issue_and_check(COMMAND_AUTO_REFRESH,  4'b0001, 2'b00, 13'h0000);
        issue_and_check(COMMAND_LOAD_MODE,     4'b0000, 2'b00, MODE_REGISTER_BL4_CL2);

        @(negedge clk);
        cmd_valid = 1'b0;
        cke_in = 1'b1;
        #1;
        check(cmd_ready, "idle stage must be ready while CKE is active");
        check({sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_we_n} == 4'b0111,
              "idle physical command must be NOP");

        @(negedge clk);
        cmd_valid = 1'b1;
        cmd_command = COMMAND_READ;
        cmd_bank = 2'b10;
        cmd_address = 13'h001A;
        cke_in = 1'b0;
        saved_count = accepted_count;
        repeat (3) begin
            @(posedge clk);
            #1;
            check(!cmd_ready && !cmd_accepted, "CKE-low backpressure must prevent issue");
            check({sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_we_n} == 4'b1111,
                  "CKE low must suppress command pins with inhibit");
            check(cmd_command == COMMAND_READ && cmd_bank == 2'b10 && cmd_address == 13'h001A,
                  "held command input must remain stable during CKE-low stall");
        end
        check(accepted_count == saved_count, "CKE-low stall must not duplicate or accept a command");
        @(negedge clk);
        cke_in = 1'b1;
        #1;
        check(cmd_ready && cmd_accepted, "held command must become issuable when CKE rises");
        @(posedge clk);
        #1;
        check(accepted_count == saved_count + 1, "held command must issue exactly once after CKE rises");
        @(negedge clk);
        cmd_valid = 1'b0;

        @(negedge clk);
        cmd_valid = 1'b1;
        cmd_command = 4'b1010;
        #1;
        check(!cmd_ready && !cmd_accepted, "invalid command encoding must not be accepted");
        check({sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_we_n} == 4'b1111,
              "invalid command encoding must present inhibit pins");

        $display("PASS: Phase 6.6 command output stage tests completed: %0d checks",
                 check_count);
        $finish;
    end

    initial begin
        $dumpfile("sim/waveforms/phase6_6_command_output_stage.vcd");
        $dumpvars(0, tb_sdram_command_output_stage);
    end
endmodule
