`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

module tb_sdram_init;
    localparam integer CLK_PERIOD_NS = 10;

    localparam logic [3:0] STATE_IDLE       = 4'd0;
    localparam logic [3:0] STATE_POWERUP    = 4'd1;
    localparam logic [3:0] STATE_PRECHARGE  = 4'd2;
    localparam logic [3:0] STATE_WAIT_TRP   = 4'd3;
    localparam logic [3:0] STATE_REFRESH_1  = 4'd4;
    localparam logic [3:0] STATE_WAIT_RFC_1 = 4'd5;
    localparam logic [3:0] STATE_REFRESH_2  = 4'd6;
    localparam logic [3:0] STATE_WAIT_RFC_2 = 4'd7;
    localparam logic [3:0] STATE_LOAD_MODE  = 4'd8;
    localparam logic [3:0] STATE_WAIT_MRD   = 4'd9;
    localparam logic [3:0] STATE_COMPLETE   = 4'd10;
    localparam integer EXPECTED_COMMANDS = 4;
    localparam integer MONITOR_TIMEOUT_CYCLES = 12000;

    logic clk;
    logic reset_n;
    logic init_start;
    logic cmd_ready;
    logic cke;
    logic cmd_valid;
    sdram_command_t cmd;
    logic [12:0] cmd_addr;
    logic [1:0] cmd_ba;
    logic init_busy;
    logic init_done;

    integer cycle_count;
    integer failure_count;
    integer accepted_count;
    integer init_start_cycle;
    integer init_done_cycle;
    integer command_cycle[0:EXPECTED_COMMANDS-1];
    sdram_command_t command_log[0:EXPECTED_COMMANDS-1];
    logic [12:0] address_log[0:EXPECTED_COMMANDS-1];
    logic [1:0] bank_log[0:EXPECTED_COMMANDS-1];

    logic was_stalled;
    sdram_command_t stalled_cmd;
    logic [12:0] stalled_addr;
    logic [1:0] stalled_ba;

    sdram_init dut (
        .clk(clk),
        .reset_n(reset_n),
        .init_start(init_start),
        .cmd_ready(cmd_ready),
        .cke(cke),
        .cmd_valid(cmd_valid),
        .cmd(cmd),
        .cmd_addr(cmd_addr),
        .cmd_ba(cmd_ba),
        .init_busy(init_busy),
        .init_done(init_done)
    );

    initial begin
        clk = 1'b0;
        forever #(CLK_PERIOD_NS / 2) clk = ~clk;
    end

    task automatic check(input logic condition, input string message);
        begin
            if (condition !== 1'b1) begin
                $display("FAIL [cycle %0d]: %s", cycle_count, message);
                failure_count = failure_count + 1;
            end else begin
                $display("PASS [cycle %0d]: %s", cycle_count, message);
            end
        end
    endtask

    task automatic monitor_check(input logic condition, input string message);
        begin
            if (condition !== 1'b1) begin
                $display("FAIL [cycle %0d]: %s", cycle_count, message);
                failure_count = failure_count + 1;
            end
        end
    endtask

    task automatic wait_negedges(input integer count);
        integer index;
        begin
            for (index = 0; index < count; index = index + 1)
                @(negedge clk);
        end
    endtask

    task automatic clear_command_log;
        begin
            accepted_count = 0;
            init_start_cycle = -1;
            init_done_cycle = -1;
        end
    endtask

    task automatic assert_reset_and_check(input string scenario);
        begin
            $display("TEST [cycle %0d]: reset assertion: %s", cycle_count, scenario);
            reset_n = 1'b0;
            init_start = 1'b0;
            #1;
            check(dut.state === STATE_IDLE, {scenario, ": state returns to INIT_IDLE"});
            check(cke === 1'b0, {scenario, ": CKE becomes LOW"});
            check(cmd_valid === 1'b0, {scenario, ": cmd_valid becomes LOW"});
            check(init_busy === 1'b0, {scenario, ": init_busy becomes LOW"});
            check(init_done === 1'b0, {scenario, ": init_done becomes LOW"});
            repeat (2) @(posedge clk);
            @(negedge clk);
            reset_n = 1'b1;
        end
    endtask

    task automatic reset_and_start;
        begin
            @(negedge clk);
            reset_n = 1'b0;
            init_start = 1'b0;
            cmd_ready = 1'b1;
            #1;
            check(dut.state === STATE_IDLE, "reset establishes INIT_IDLE");
            check(cke === 1'b0, "reset establishes CKE LOW");
            check(cmd_valid === 1'b0, "reset establishes cmd_valid LOW");
            check(init_busy === 1'b0, "reset establishes init_busy LOW");
            check(init_done === 1'b0, "reset establishes init_done LOW");
            repeat (2) @(posedge clk);
            @(negedge clk);
            reset_n = 1'b1;
            clear_command_log();
        end
    endtask

    task automatic start_initialization;
        begin
            @(negedge clk);
            init_start = 1'b1;
            @(negedge clk);
            init_start = 1'b0;
        end
    endtask

    task automatic wait_for_state(
        input logic [3:0] expected_state,
        input string state_name
    );
        integer elapsed;
        begin
            elapsed = 0;
            while (dut.state !== expected_state &&
                   elapsed < MONITOR_TIMEOUT_CYCLES) begin
                @(negedge clk);
                elapsed = elapsed + 1;
            end
            check(dut.state === expected_state,
                  $sformatf("entered %s (state=%0d)", state_name, dut.state));
        end
    endtask

    task automatic test_reset_in_state(
        input logic [3:0] target_state,
        input string state_name,
        input integer hold_cycles
    );
        begin
            $display("TEST [cycle %0d]: reset while in %s", cycle_count, state_name);
            reset_and_start();
            start_initialization();
            wait_for_state(target_state, state_name);

            if (dut.state === target_state) begin
                wait_negedges(hold_cycles);
                check(dut.state === target_state,
                      $sformatf("%s still active before reset", state_name));
                assert_reset_and_check(state_name);
            end else begin
                check(1'b0, $sformatf("%s was not reached; reset test skipped", state_name));
                assert_reset_and_check("failed state synchronization cleanup");
            end
        end
    endtask

    task automatic wait_for_command(
        input sdram_command_t expected_command,
        input string command_name
    );
        integer elapsed;
        begin
            elapsed = 0;
            while (!(cmd_valid === 1'b1 && cmd === expected_command) &&
                   elapsed < MONITOR_TIMEOUT_CYCLES) begin
                @(negedge clk);
                elapsed = elapsed + 1;
            end
            check(cmd_valid === 1'b1 && cmd === expected_command,
                  $sformatf("presented %s command", command_name));
        end
    endtask

    task automatic hold_backpressured_command(
        input sdram_command_t expected_command,
        input string command_name
    );
        integer before_count;
        sdram_command_t saved_cmd;
        logic [12:0] saved_addr;
        logic [1:0] saved_ba;
        integer index;
        begin
            wait_for_command(expected_command, command_name);
            saved_cmd = cmd;
            saved_addr = cmd_addr;
            saved_ba = cmd_ba;
            before_count = accepted_count;
            check(cmd_ready === 1'b0, {command_name, ": ready is LOW"});

            for (index = 0; index < 4; index = index + 1) begin
                @(negedge clk);
                check(cmd_valid === 1'b1,
                      {command_name, ": valid remains HIGH under backpressure"});
                check(cmd === saved_cmd,
                      {command_name, ": command remains stable under backpressure"});
                check(cmd_addr === saved_addr,
                      {command_name, ": address remains stable under backpressure"});
                check(cmd_ba === saved_ba,
                      {command_name, ": bank remains stable under backpressure"});
                check(accepted_count == before_count,
                      {command_name, ": no command accepted while ready is LOW"});
            end

            cmd_ready = 1'b1;
            @(negedge clk);
            check(accepted_count == before_count + 1,
                  {command_name, ": exactly one command accepted when ready rises"});
        end
    endtask

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            cycle_count = 0;
            was_stalled = 1'b0;
        end else begin
            cycle_count = cycle_count + 1;

            if (init_start && dut.state === STATE_IDLE)
                init_start_cycle = cycle_count;

            if (was_stalled) begin
                monitor_check(cmd_valid === 1'b1, "valid retained after stalled cycle");
                monitor_check(cmd === stalled_cmd, "stalled command payload retained");
                monitor_check(cmd_addr === stalled_addr, "stalled address retained");
                monitor_check(cmd_ba === stalled_ba, "stalled bank retained");
            end

            if (cmd_valid && cmd_ready) begin
                if (accepted_count < EXPECTED_COMMANDS) begin
                    command_log[accepted_count] = cmd;
                    address_log[accepted_count] = cmd_addr;
                    bank_log[accepted_count] = cmd_ba;
                    command_cycle[accepted_count] = cycle_count;
                end
                $display(
                    "MON cycle=%0d cmd=%0d addr=%h ba=%b cke=%b accepted=1",
                    cycle_count, cmd, cmd_addr, cmd_ba, cke
                );
                accepted_count = accepted_count + 1;
            end

            if (init_done && init_done_cycle < 0)
                init_done_cycle = cycle_count;

            if (dut.state === STATE_IDLE || dut.state === STATE_COMPLETE)
                monitor_check(init_busy === 1'b0, "init_busy LOW in IDLE/COMPLETE");
            else
                monitor_check(init_busy === 1'b1, "init_busy HIGH during initialization");

            if (dut.state === STATE_POWERUP ||
                dut.state === STATE_WAIT_TRP ||
                dut.state === STATE_WAIT_RFC_1 ||
                dut.state === STATE_WAIT_RFC_2 ||
                dut.state === STATE_WAIT_MRD)
                monitor_check(cmd_valid === 1'b0, "no command request in a timing wait state");

            if (dut.state === STATE_COMPLETE)
                monitor_check(cmd_valid === 1'b0, "no command request after completion");

            was_stalled = cmd_valid && !cmd_ready;
            if (was_stalled) begin
                stalled_cmd = cmd;
                stalled_addr = cmd_addr;
                stalled_ba = cmd_ba;
            end
        end
    end

    initial begin
        integer precharge_cycle;
        integer refresh1_cycle;
        integer refresh2_cycle;
        integer mode_cycle;

        $dumpfile("sim/waveforms/phase2_init.vcd");
        $dumpvars(0, tb_sdram_init);

        reset_n = 1'b0;
        init_start = 1'b0;
        cmd_ready = 1'b1;
        failure_count = 0;
        cycle_count = 0;
        accepted_count = 0;
        init_start_cycle = -1;
        init_done_cycle = -1;
        was_stalled = 1'b0;

        $display("TEST: parameter sanity");
        check(dut.POWERUP_DELAY_CYCLES > 0, "power-up timing parameter is nonzero");
        check(dut.TRP_WAIT_CYCLES > 0, "tRP timing parameter is nonzero");
        check(dut.TRFC_WAIT_CYCLES > 0, "tRFC timing parameter is nonzero");
        check(dut.TMRD_WAIT_CYCLES > 0, "tMRD timing parameter is nonzero");

        repeat (3) @(posedge clk);
        check(cke === 1'b0, "reset holds CKE LOW");
        check(cmd_valid === 1'b0, "reset holds cmd_valid LOW");
        check(init_done === 1'b0, "reset holds init_done LOW");
        check(init_busy === 1'b0, "reset holds init_busy LOW");

        $display("TEST: reset before init_start and delayed init_start");
        @(negedge clk);
        reset_n = 1'b1;
        wait_negedges(5);
        check(dut.state === STATE_IDLE, "remains in INIT_IDLE before init_start");
        check(cke === 1'b0, "CKE remains LOW before init_start");
        check(cmd_valid === 1'b0, "no command before init_start");

        $display("TEST: normal initialization and exact timing");
        reset_and_start();
        start_initialization();
        wait_for_state(STATE_POWERUP, "INIT_POWERUP_WAIT");
        check(cke === 1'b1, "CKE rises during power-up wait");
        check(init_busy === 1'b1, "init_busy asserted during power-up wait");
        wait_for_state(STATE_PRECHARGE, "INIT_PRECHARGE_ALL");
        check(cmd_valid === 1'b1, "PRECHARGE request valid after power-up wait");
        check(accepted_count == 0, "no command accepted before first PRECHARGE handshake");
        wait_for_state(STATE_COMPLETE, "INIT_COMPLETE");
        wait_negedges(1);

        check(init_done === 1'b1, "init_done asserted after tMRD");
        check(init_busy === 1'b0, "init_busy deasserted after completion");
        check(accepted_count == EXPECTED_COMMANDS, "exactly four initialization commands accepted");
        check(command_log[0] === COMMAND_PRECHARGE, "PRECHARGE ALL occurs first");
        check(address_log[0] === 13'h0400, "PRECHARGE ALL address has A10 high");
        check(bank_log[0] === 2'b00, "PRECHARGE ALL bank is BA=00");
        check(command_log[1] === COMMAND_AUTO_REFRESH, "AUTO REFRESH #1 occurs second");
        check(command_log[2] === COMMAND_AUTO_REFRESH, "AUTO REFRESH #2 occurs third");
        check(command_log[3] === COMMAND_LOAD_MODE, "LOAD MODE REGISTER occurs fourth");
        check(address_log[3] === 13'h022, "mode-register address equals 13'h022");
        check(bank_log[3] === 2'b00, "mode-register bank address is BA=00");

        precharge_cycle = command_cycle[0];
        refresh1_cycle = command_cycle[1];
        refresh2_cycle = command_cycle[2];
        mode_cycle = command_cycle[3];
        check(precharge_cycle - init_start_cycle == 10000,
              "first command occurs exactly 10000 cycles after init_start");
        check(refresh1_cycle - precharge_cycle == TRP_CYCLES,
              "PRECHARGE to AUTO REFRESH #1 is exactly tRP cycles");
        check(refresh1_cycle - precharge_cycle >= TRP_CYCLES,
              "PRECHARGE to AUTO REFRESH #1 meets minimum tRP");
        check(refresh2_cycle - refresh1_cycle == TRFC_CYCLES,
              "AUTO REFRESH #1 to #2 is exactly tRFC cycles");
        check(refresh2_cycle - refresh1_cycle >= TRFC_CYCLES,
              "AUTO REFRESH #1 to #2 meets minimum tRFC");
        check(mode_cycle - refresh2_cycle == TRFC_CYCLES,
              "AUTO REFRESH #2 to LOAD MODE REGISTER is exactly tRFC cycles");
        check(mode_cycle - refresh2_cycle >= TRFC_CYCLES,
              "AUTO REFRESH #2 to LOAD MODE REGISTER meets minimum tRFC");
        check(init_done_cycle - mode_cycle == TMRD_CYCLES,
              "LOAD MODE REGISTER to init_done is exactly tMRD cycles");
        check(init_done_cycle - mode_cycle >= TMRD_CYCLES,
              "LOAD MODE REGISTER to init_done meets minimum tMRD");

        wait_negedges(5);
        check(init_done === 1'b1, "init_done remains asserted after completion");
        check(accepted_count == EXPECTED_COMMANDS, "no duplicate or post-completion commands");

        $display("TEST: backpressure on PRECHARGE and AUTO REFRESH #1");
        reset_and_start();
        cmd_ready = 1'b0;
        start_initialization();
        wait_for_command(COMMAND_PRECHARGE, "PRECHARGE ALL");
        hold_backpressured_command(COMMAND_PRECHARGE, "PRECHARGE ALL");
        cmd_ready = 1'b0;
        hold_backpressured_command(COMMAND_AUTO_REFRESH, "AUTO REFRESH #1");

        $display("TEST: reset in each required FSM wait state");
        test_reset_in_state(STATE_POWERUP, "INIT_POWERUP_WAIT", 2);
        test_reset_in_state(STATE_WAIT_TRP, "INIT_WAIT_TRP", 0);
        test_reset_in_state(STATE_WAIT_RFC_1, "INIT_WAIT_TRFC_1", 2);
        test_reset_in_state(STATE_WAIT_RFC_2, "INIT_WAIT_TRFC_2", 2);
        test_reset_in_state(STATE_WAIT_MRD, "INIT_WAIT_TMRD", 1);

        if (failure_count == 0) begin
            $display("PASS: SDRAM initialization verification correction completed");
            $finish;
        end else begin
            $display("FAIL: found %0d verification failure(s)", failure_count);
            $fatal(1, "SDRAM_INIT_VERIFICATION_FAILED");
        end
    end

    initial begin
        #(CLK_PERIOD_NS * (MONITOR_TIMEOUT_CYCLES * 7));
        $display("FAIL [cycle %0d]: testbench timeout", cycle_count);
        $fatal(1, "SDRAM_INIT_TEST_TIMEOUT");
    end
endmodule
