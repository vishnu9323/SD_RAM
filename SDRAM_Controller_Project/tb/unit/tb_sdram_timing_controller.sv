`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

module tb_sdram_timing_controller;
    localparam integer CLOCK_PERIOD_NS = 10;
    localparam integer RANDOM_COUNT = 500;
    localparam integer TRAS_MAX_CYCLES_TB =
        (TRAS_MAX_NS * 1000 + TARGET_CLOCK_PERIOD_PS - 1) /
        TARGET_CLOCK_PERIOD_PS;
    localparam integer TRAS_WARNING_LEAD_CYCLES_TB = 32;
    localparam integer TRAS_WARNING_AGE_TB =
        TRAS_MAX_CYCLES_TB - TRAS_WARNING_LEAD_CYCLES_TB;

    logic clk;
    logic reset_n;
    logic initialization_done;

    logic query_valid;
    sdram_command_t proposed_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] proposed_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] proposed_address;

    logic command_accepted;
    sdram_command_t accepted_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] accepted_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] accepted_address;

    logic write_burst_complete;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] write_burst_bank;

    logic command_allowed;
    logic timing_violation;
    timing_violation_t violation_code;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] violation_bank;
    logic [SDRAM_BANK_COUNT-1:0] bank_active_vector;
    logic [31:0] bank_active_age_vector;
    logic [31:0] bank_precharge_age_vector;
    logic [31:0] global_timing_age_vector;
    logic [SDRAM_BANK_COUNT*14-1:0] bank_tras_max_age_vector;
    logic [SDRAM_BANK_COUNT-1:0] bank_tras_max_warning;
    logic [SDRAM_BANK_COUNT-1:0] bank_tras_max_deadline;
    logic refresh_recovery_done;

    integer cycle_count;
    integer check_count;
    integer failure_count;
    logic [31:0] random_state;

    sdram_timing_controller dut (
        .clk(clk),
        .reset_n(reset_n),
        .initialization_done(initialization_done),
        .query_valid(query_valid),
        .proposed_command(proposed_command),
        .proposed_bank(proposed_bank),
        .proposed_address(proposed_address),
        .command_accepted(command_accepted),
        .accepted_command(accepted_command),
        .accepted_bank(accepted_bank),
        .accepted_address(accepted_address),
        .write_burst_complete(write_burst_complete),
        .write_burst_bank(write_burst_bank),
        .command_allowed(command_allowed),
        .timing_violation(timing_violation),
        .violation_code(violation_code),
        .violation_bank(violation_bank),
        .bank_active_vector(bank_active_vector),
        .bank_active_age_vector(bank_active_age_vector),
        .bank_precharge_age_vector(bank_precharge_age_vector),
        .global_timing_age_vector(global_timing_age_vector),
        .bank_tras_max_age_vector(bank_tras_max_age_vector),
        .bank_tras_max_warning(bank_tras_max_warning),
        .bank_tras_max_deadline(bank_tras_max_deadline),
        .refresh_recovery_done(refresh_recovery_done)
    );

    initial begin
        clk = 1'b0;
        forever #(CLOCK_PERIOD_NS/2) clk = ~clk;
    end

    task automatic require(input logic condition,
                           input string test_name,
                           input string expected,
                           input string actual,
                           input logic [SDRAM_BANK_ADDR_WIDTH-1:0] bank,
                           input sdram_command_t command,
                           input integer elapsed);
        begin
            check_count = check_count + 1;
            if (condition !== 1'b1) begin
                failure_count = failure_count + 1;
                $display("FAIL: %s | expected=%s | actual=%s | bank=%0d | command=%0d | elapsed=%0d",
                         test_name, expected, actual, bank, command, elapsed);
                $fatal(1, "TIMING_CONTROLLER_TEST_FAILED");
            end
        end
    endtask

    task automatic wait_cycles(input integer count);
        integer index;
        begin
            for (index = 0; index < count; index = index + 1)
                @(posedge clk);
        end
    endtask

    task automatic wait_active_age(input logic [1:0] bank,
                                   input integer target);
        begin
            while (bank_active_age_vector[bank*8 +: 8] < target) begin
                @(posedge clk);
                #1;
            end
            #1;
        end
    endtask

    task automatic wait_precharge_age(input logic [1:0] bank,
                                      input integer target);
        begin
            while (bank_precharge_age_vector[bank*8 +: 8] < target) begin
                @(posedge clk);
                #1;
            end
            #1;
        end
    endtask

    task automatic wait_tras_max_age(input logic [1:0] bank,
                                     input integer target);
        integer elapsed;
        begin
            elapsed = 0;
            while (bank_tras_max_age_vector[bank*14 +: 14] < target &&
                   elapsed < target + 10) begin
                @(posedge clk);
                #1;
                elapsed = elapsed + 1;
            end
            require(bank_tras_max_age_vector[bank*14 +: 14] == target,
                    "tRAS maximum age reaches requested boundary",
                    $sformatf("age=%0d", target),
                    $sformatf("age=%0d", bank_tras_max_age_vector[bank*14 +: 14]),
                    bank, COMMAND_NOP, elapsed);
        end
    endtask

    task automatic wait_global_age(input integer offset,
                                   input integer target);
        begin
            while (global_timing_age_vector[offset*8 +: 8] < target) begin
                @(posedge clk);
                #1;
            end
            #1;
        end
    endtask

    task automatic clear_inputs;
        begin
            query_valid = 1'b0;
            proposed_command = COMMAND_NOP;
            proposed_bank = 2'd0;
            proposed_address = '0;
            command_accepted = 1'b0;
            accepted_command = COMMAND_NOP;
            accepted_bank = 2'd0;
            accepted_address = '0;
            write_burst_complete = 1'b0;
            write_burst_bank = 2'd0;
        end
    endtask

    task automatic reset_dut(input string test_name);
        begin
            @(negedge clk);
            reset_n = 1'b0;
            initialization_done = 1'b0;
            clear_inputs();
            #1;
            require(command_allowed === 1'b0,
                    test_name, "no query allowed", "checked reset state",
                    2'd0, proposed_command, 0);
            require(bank_active_vector == '0,
                    test_name, "all banks idle", $sformatf("vector=%b", bank_active_vector),
                    2'd0, proposed_command, 0);
            require(violation_code == VIOL_NONE,
                    test_name, "no violation with no query", $sformatf("code=%0d", violation_code),
                    2'd0, proposed_command, 0);
            require(refresh_recovery_done === 1'b0,
                    test_name, "refresh recovery reset", "refresh_recovery_done=0",
                    2'd0, proposed_command, 0);
            repeat (2) @(posedge clk);
            @(negedge clk);
            reset_n = 1'b1;
        end
    endtask

    task automatic set_query(input sdram_command_t command,
                             input logic [1:0] bank,
                             input logic [12:0] address);
        begin
            query_valid = 1'b1;
            proposed_command = command;
            proposed_bank = bank;
            proposed_address = address;
            #1;
        end
    endtask

    task automatic check_query(input string test_name,
                               input logic expected_allowed,
                               input timing_violation_t expected_code,
                               input integer elapsed);
        begin
            require(command_allowed === expected_allowed,
                    test_name,
                    expected_allowed ? "allowed" : "rejected",
                    $sformatf("%s, active_age=%0d, bank_age_valid=%b, write_data_valid=%b",
                              command_allowed ? "allowed" : "rejected",
                              bank_active_age_vector[proposed_bank*8 +: 8],
                              dut.bank_active_age_valid[proposed_bank],
                              dut.bank_write_data_valid[proposed_bank]),
                    proposed_bank, proposed_command, elapsed);
            if (!expected_allowed)
                require(violation_code == expected_code,
                        test_name,
                        $sformatf("code=%0d", expected_code),
                        $sformatf("code=%0d", violation_code),
                        proposed_bank, proposed_command, elapsed);
            else
                require(timing_violation === 1'b0,
                        test_name, "no violation", $sformatf("violation=%b", timing_violation),
                        proposed_bank, proposed_command, elapsed);
        end
    endtask

    task automatic end_query;
        begin
            query_valid = 1'b0;
        end
    endtask

    task automatic accept_command(input sdram_command_t command,
                                  input logic [1:0] bank,
                                  input logic [12:0] address);
        begin
            @(negedge clk);
            command_accepted = 1'b1;
            accepted_command = command;
            accepted_bank = bank;
            accepted_address = address;
            @(posedge clk);
            #1;
            command_accepted = 1'b0;
        end
    endtask

    task automatic complete_write(input logic [1:0] bank);
        begin
            @(negedge clk);
            write_burst_complete = 1'b1;
            write_burst_bank = bank;
            @(posedge clk);
            #1;
            write_burst_complete = 1'b0;
        end
    endtask

    // Timestamp-based independent reference model.
    logic ref_bank_active [0:SDRAM_BANK_COUNT-1];
    logic ref_active_valid [0:SDRAM_BANK_COUNT-1];
    integer ref_active_stamp [0:SDRAM_BANK_COUNT-1];
    logic ref_precharge_valid [0:SDRAM_BANK_COUNT-1];
    integer ref_precharge_stamp [0:SDRAM_BANK_COUNT-1];
    logic ref_read_valid [0:SDRAM_BANK_COUNT-1];
    integer ref_read_stamp [0:SDRAM_BANK_COUNT-1];
    logic ref_write_data_valid [0:SDRAM_BANK_COUNT-1];
    integer ref_write_data_stamp [0:SDRAM_BANK_COUNT-1];
    logic ref_write_pending [0:SDRAM_BANK_COUNT-1];

    logic ref_global_active_valid;
    integer ref_global_active_stamp;
    logic ref_mrd_valid;
    integer ref_mrd_stamp;
    logic ref_rfc_valid;
    integer ref_rfc_stamp;
    integer ref_refresh_stamp;

    integer ref_index;

    task automatic reset_reference;
        begin
            for (ref_index = 0; ref_index < SDRAM_BANK_COUNT; ref_index = ref_index + 1) begin
                ref_bank_active[ref_index] = 1'b0;
                ref_active_valid[ref_index] = 1'b0;
                ref_active_stamp[ref_index] = 0;
                ref_precharge_valid[ref_index] = 1'b0;
                ref_precharge_stamp[ref_index] = 0;
                ref_read_valid[ref_index] = 1'b0;
                ref_read_stamp[ref_index] = 0;
                ref_write_data_valid[ref_index] = 1'b0;
                ref_write_data_stamp[ref_index] = 0;
                ref_write_pending[ref_index] = 1'b0;
            end
            ref_global_active_valid = 1'b0;
            ref_global_active_stamp = 0;
            ref_mrd_valid = 1'b0;
            ref_mrd_stamp = 0;
            ref_rfc_valid = 1'b0;
            ref_rfc_stamp = 0;
            ref_refresh_stamp = 0;
        end
    endtask

    function integer elapsed_since(input integer stamp);
        begin
            elapsed_since = cycle_count - stamp;
        end
    endfunction

    function timing_violation_t reference_allowed(
        input sdram_command_t command,
        input logic [1:0] bank,
        input logic [12:0] address
    );
        integer elapsed;
        begin
            reference_allowed = VIOL_NONE;

            if (!initialization_done)
                reference_allowed = VIOL_NOT_INITIALIZED;
            else if (elapsed_since(ref_refresh_stamp) >= TREFI_CYCLES &&
                     command != COMMAND_NOP && command != COMMAND_INHIBIT &&
                     command != COMMAND_BURST_TERM &&
                     command != COMMAND_PRECHARGE &&
                     command != COMMAND_AUTO_REFRESH)
                reference_allowed = VIOL_T_REF;
            else if (ref_mrd_valid && elapsed_since(ref_mrd_stamp) < TMRD_CYCLES &&
                     command != COMMAND_NOP && command != COMMAND_INHIBIT)
                reference_allowed = VIOL_T_MRD;
            else if (ref_rfc_valid && elapsed_since(ref_rfc_stamp) < TRFC_CYCLES &&
                     command != COMMAND_NOP && command != COMMAND_INHIBIT)
                reference_allowed = VIOL_T_RFC;
            else begin
                case (command)
                    COMMAND_ACTIVE: begin
                        if (ref_bank_active[bank])
                            reference_allowed = VIOL_BANK_ALREADY_ACTIVE;
                        else if (ref_precharge_valid[bank] &&
                                 elapsed_since(ref_precharge_stamp[bank]) < TRP_CYCLES)
                            reference_allowed = VIOL_T_RP;
                        else if (ref_active_valid[bank] &&
                                 elapsed_since(ref_active_stamp[bank]) < TRC_CYCLES)
                            reference_allowed = VIOL_T_RC;
                        else if (ref_global_active_valid &&
                                 elapsed_since(ref_global_active_stamp) < TRRD_CYCLES)
                            reference_allowed = VIOL_T_RRD;
                    end

                    COMMAND_READ,
                    COMMAND_WRITE: begin
                        if (!ref_bank_active[bank])
                            reference_allowed = VIOL_BANK_NOT_ACTIVE;
                        else if (!ref_active_valid[bank] ||
                                 elapsed_since(ref_active_stamp[bank]) < TRCD_CYCLES)
                            reference_allowed = VIOL_T_RCD;
                    end

                    COMMAND_PRECHARGE: begin
                        if (address[10]) begin
                            for (ref_index = 0;
                                 ref_index < SDRAM_BANK_COUNT;
                                 ref_index = ref_index + 1) begin
                                if (reference_allowed == VIOL_NONE && ref_bank_active[ref_index]) begin
                                    elapsed = elapsed_since(ref_active_stamp[ref_index]);
                                    if (elapsed < TRAS_MIN_CYCLES)
                                        reference_allowed = VIOL_T_RAS;
                                    else if (ref_write_pending[ref_index] ||
                                             (ref_write_data_valid[ref_index] &&
                                              elapsed_since(ref_write_data_stamp[ref_index]) < TWR_MANUAL_CYCLES))
                                        reference_allowed = VIOL_T_WR;
                                    else if (ref_read_valid[ref_index] &&
                                             elapsed_since(ref_read_stamp[ref_index]) < TREAD_PRECHARGE_CYCLES)
                                        reference_allowed = VIOL_READ_PRECHARGE;
                                end
                            end
                        end else begin
                            if (!ref_bank_active[bank])
                                reference_allowed = VIOL_BANK_NOT_ACTIVE;
                            else if (elapsed_since(ref_active_stamp[bank]) < TRAS_MIN_CYCLES)
                                reference_allowed = VIOL_T_RAS;
                            else if (ref_write_pending[bank] ||
                                     (ref_write_data_valid[bank] &&
                                      elapsed_since(ref_write_data_stamp[bank]) < TWR_MANUAL_CYCLES))
                                reference_allowed = VIOL_T_WR;
                            else if (ref_read_valid[bank] &&
                                     elapsed_since(ref_read_stamp[bank]) < TREAD_PRECHARGE_CYCLES)
                                reference_allowed = VIOL_READ_PRECHARGE;
                        end
                    end

                    COMMAND_AUTO_REFRESH: begin
                        for (ref_index = 0;
                             ref_index < SDRAM_BANK_COUNT;
                             ref_index = ref_index + 1) begin
                            if (reference_allowed == VIOL_NONE && ref_bank_active[ref_index])
                                reference_allowed = VIOL_BANK_NOT_IDLE;
                            else if (reference_allowed == VIOL_NONE &&
                                     ref_precharge_valid[ref_index] &&
                                     elapsed_since(ref_precharge_stamp[ref_index]) < TRP_CYCLES)
                                reference_allowed = VIOL_T_RP;
                        end
                    end

                    COMMAND_LOAD_MODE: begin
                        for (ref_index = 0;
                             ref_index < SDRAM_BANK_COUNT;
                             ref_index = ref_index + 1) begin
                            if (reference_allowed == VIOL_NONE && ref_bank_active[ref_index])
                                reference_allowed = VIOL_BANK_NOT_IDLE;
                            else if (reference_allowed == VIOL_NONE &&
                                     ref_precharge_valid[ref_index] &&
                                     elapsed_since(ref_precharge_stamp[ref_index]) < TRP_CYCLES)
                                reference_allowed = VIOL_T_RP;
                        end
                    end

                    COMMAND_NOP,
                    COMMAND_INHIBIT,
                    COMMAND_BURST_TERM:
                        reference_allowed = VIOL_NONE;

                    default:
                        reference_allowed = VIOL_INVALID_COMMAND;
                endcase
            end
        end
    endfunction

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            reset_reference();
            cycle_count = 0;
        end else begin
            cycle_count = cycle_count + 1;

            if (command_accepted) begin
                case (accepted_command)
                    COMMAND_ACTIVE: begin
                        ref_bank_active[accepted_bank] = 1'b1;
                        ref_active_valid[accepted_bank] = 1'b1;
                        ref_active_stamp[accepted_bank] = cycle_count;
                        ref_precharge_valid[accepted_bank] = 1'b0;
                        ref_read_valid[accepted_bank] = 1'b0;
                        ref_write_data_valid[accepted_bank] = 1'b0;
                        ref_global_active_valid = 1'b1;
                        ref_global_active_stamp = cycle_count;
                    end
                    COMMAND_READ: begin
                        ref_read_valid[accepted_bank] = 1'b1;
                        ref_read_stamp[accepted_bank] = cycle_count;
                    end
                    COMMAND_WRITE: begin
                        ref_write_pending[accepted_bank] = 1'b1;
                        ref_write_data_valid[accepted_bank] = 1'b0;
                    end
                    COMMAND_PRECHARGE: begin
                        if (accepted_address[10]) begin
                            for (ref_index = 0;
                                 ref_index < SDRAM_BANK_COUNT;
                                 ref_index = ref_index + 1) begin
                                ref_bank_active[ref_index] = 1'b0;
                                ref_precharge_valid[ref_index] = 1'b1;
                                ref_precharge_stamp[ref_index] = cycle_count;
                                ref_read_valid[ref_index] = 1'b0;
                                ref_write_data_valid[ref_index] = 1'b0;
                            end
                        end else begin
                            ref_bank_active[accepted_bank] = 1'b0;
                            ref_precharge_valid[accepted_bank] = 1'b1;
                            ref_precharge_stamp[accepted_bank] = cycle_count;
                            ref_read_valid[accepted_bank] = 1'b0;
                            ref_write_data_valid[accepted_bank] = 1'b0;
                        end
                    end
                    COMMAND_AUTO_REFRESH: begin
                        ref_rfc_valid = 1'b1;
                        ref_rfc_stamp = cycle_count;
                        ref_refresh_stamp = cycle_count;
                        for (ref_index = 0;
                             ref_index < SDRAM_BANK_COUNT;
                             ref_index = ref_index + 1) begin
                            ref_bank_active[ref_index] = 1'b0;
                            ref_precharge_valid[ref_index] = 1'b1;
                            ref_precharge_stamp[ref_index] = cycle_count;
                        end
                    end
                    COMMAND_LOAD_MODE: begin
                        ref_mrd_valid = 1'b1;
                        ref_mrd_stamp = cycle_count;
                    end
                    default: begin
                    end
                endcase
            end

            if (write_burst_complete) begin
                ref_write_pending[write_burst_bank] = 1'b0;
                ref_write_data_valid[write_burst_bank] = 1'b1;
                ref_write_data_stamp[write_burst_bank] = cycle_count;
            end
        end
    end

    function automatic logic [31:0] xorshift32(input logic [31:0] value);
        logic [31:0] shifted;
        begin
            shifted = value ^ (value << 13);
            shifted = shifted ^ (shifted >> 17);
            xorshift32 = shifted ^ (shifted << 5);
        end
    endfunction

    initial begin
        integer random_index;
        integer command_choice;
        logic [31:0] random_word;
        logic [1:0] random_bank;
        logic [12:0] random_address;
        sdram_command_t random_command;
        timing_violation_t ref_code;

        $dumpfile("sim/waveforms/phase5_timing_controller.vcd");
        $dumpvars(0, tb_sdram_timing_controller);

        clk = 1'b0;
        reset_n = 1'b1;
        initialization_done = 1'b0;
        clear_inputs();
        cycle_count = 0;
        check_count = 0;
        failure_count = 0;
        random_state = 32'hA5A55A5A;
        reset_reference();

        reset_dut("reset clears all timing history");
        initialization_done = 1'b1;

        // Initialization blocks commands before init_done.
        initialization_done = 1'b0;
        set_query(COMMAND_ACTIVE, 2'd0, 13'd0);
        check_query("commands rejected before initialization", 1'b0,
                    VIOL_NOT_INITIALIZED, 0);
        end_query();
        initialization_done = 1'b1;

        // ACTIVE -> READ tRCD boundary.
        accept_command(COMMAND_ACTIVE, 2'd0, 13'd0);
        set_query(COMMAND_READ, 2'd0, 13'd0);
        check_query("ACTIVE to READ before tRCD", 1'b0, VIOL_T_RCD, 0);
        end_query();
        wait_active_age(2'd0, 1);
        set_query(COMMAND_READ, 2'd0, 13'd0);
        check_query("ACTIVE to READ before exact tRCD boundary", 1'b0, VIOL_T_RCD, 1);
        end_query();
        wait_active_age(2'd0, 2);
        set_query(COMMAND_READ, 2'd0, 13'd0);
        check_query("ACTIVE to READ at tRCD", 1'b1, VIOL_NONE, 2);
        end_query();
        accept_command(COMMAND_READ, 2'd0, 13'd0);

        // ACTIVE -> WRITE tRCD boundary.
        set_query(COMMAND_WRITE, 2'd0, 13'd0);
        check_query("ACTIVE to WRITE at tRCD", 1'b1, VIOL_NONE, 2);
        end_query();

        // Isolated tRAS boundary in a fresh active-bank scenario.
        reset_dut("reset before isolated tRAS scenario");
        initialization_done = 1'b1;
        accept_command(COMMAND_ACTIVE, 2'd0, 13'd0);
        wait_active_age(2'd0, 4);
        set_query(COMMAND_PRECHARGE, 2'd0, 13'd0);
        check_query("PRECHARGE before tRAS", 1'b0, VIOL_T_RAS, 4);
        end_query();
        wait_active_age(2'd0, 5);
        set_query(COMMAND_PRECHARGE, 2'd0, 13'd0);
        check_query("PRECHARGE at tRAS boundary", 1'b1, VIOL_NONE, 5);
        end_query();
        accept_command(COMMAND_PRECHARGE, 2'd0, 13'd0);

        // PRECHARGE -> ACTIVE tRP boundary.
        set_query(COMMAND_ACTIVE, 2'd0, 13'd0);
        check_query("ACTIVE before tRP", 1'b0, VIOL_T_RP, 0);
        end_query();
        wait_precharge_age(2'd0, 1);
        set_query(COMMAND_ACTIVE, 2'd0, 13'd0);
        check_query("ACTIVE before exact tRP boundary", 1'b0, VIOL_T_RP, 1);
        end_query();
        wait_precharge_age(2'd0, 2);
        set_query(COMMAND_ACTIVE, 2'd0, 13'd0);
        check_query("ACTIVE at tRP boundary", 1'b1, VIOL_NONE, 2);
        end_query();

        // Accepted ACTIVE and same-bank tRC boundary.
        accept_command(COMMAND_ACTIVE, 2'd0, 13'd0);

        // Cross-bank tRRD boundary.
        set_query(COMMAND_ACTIVE, 2'd1, 13'd0);
        check_query("cross-bank ACTIVE before tRRD", 1'b0, VIOL_T_RRD, 0);
        end_query();
        wait_cycles(1);
        set_query(COMMAND_ACTIVE, 2'd1, 13'd0);
        check_query("cross-bank ACTIVE before exact tRRD", 1'b0, VIOL_T_RRD, 1);
        end_query();
        wait_cycles(1);
        set_query(COMMAND_ACTIVE, 2'd1, 13'd0);
        check_query("cross-bank ACTIVE at tRRD", 1'b1, VIOL_NONE, 2);
        end_query();
        accept_command(COMMAND_ACTIVE, 2'd1, 13'd0);

        // Write recovery from final data beat.
        reset_dut("reset before write recovery scenario");
        initialization_done = 1'b1;
        accept_command(COMMAND_ACTIVE, 2'd2, 13'd0);
        wait_cycles(2);
        accept_command(COMMAND_WRITE, 2'd2, 13'd0);
        wait_active_age(2'd2, 5);
        set_query(COMMAND_PRECHARGE, 2'd2, 13'd0);
        check_query("PRECHARGE before final write beat", 1'b0, VIOL_T_WR, 0);
        end_query();
        complete_write(2'd2);
        set_query(COMMAND_PRECHARGE, 2'd2, 13'd0);
        check_query("PRECHARGE before tWR from final beat", 1'b0, VIOL_T_WR, 0);
        end_query();
        wait_cycles(1);
        set_query(COMMAND_PRECHARGE, 2'd2, 13'd0);
        check_query("PRECHARGE before exact tWR", 1'b0, VIOL_T_WR, 1);
        end_query();
        wait_cycles(1);
        set_query(COMMAND_PRECHARGE, 2'd2, 13'd0);
        check_query("PRECHARGE at tWR from final beat", 1'b1, VIOL_NONE, 2);
        end_query();

        // READ-to-PRECHARGE BL4/CL2 boundary.
        accept_command(COMMAND_PRECHARGE, 2'd2, 13'd0);
        accept_command(COMMAND_ACTIVE, 2'd2, 13'd0);
        wait_active_age(2'd2, 5);
        accept_command(COMMAND_READ, 2'd2, 13'd0);
        set_query(COMMAND_PRECHARGE, 2'd2, 13'd0);
        check_query("READ to PRECHARGE before BL4/CL2 boundary", 1'b0,
                    VIOL_READ_PRECHARGE, 0);
        end_query();
        wait_cycles(3);
        set_query(COMMAND_PRECHARGE, 2'd2, 13'd0);
        check_query("READ to PRECHARGE before exact boundary", 1'b0,
                    VIOL_READ_PRECHARGE, 3);
        end_query();
        wait_cycles(1);
        set_query(COMMAND_PRECHARGE, 2'd2, 13'd0);
        check_query("READ to PRECHARGE at BL4/CL2 boundary", 1'b1,
                    VIOL_NONE, 4);
        end_query();

        // AREF and tRFC boundaries.
        reset_dut("reset before refresh scenario");
        initialization_done = 1'b1;
        accept_command(COMMAND_PRECHARGE, 2'd0, 13'h0400);
        wait_cycles(TRP_CYCLES);
        set_query(COMMAND_AUTO_REFRESH, 2'd0, 13'd0);
        check_query("AUTO REFRESH allowed after PRECHARGE ALL", 1'b1,
                    VIOL_NONE, 2);
        end_query();
        accept_command(COMMAND_AUTO_REFRESH, 2'd0, 13'd0);
        require(refresh_recovery_done === 1'b0,
                "refresh recovery starts low", "low at accepted AUTO REFRESH",
                $sformatf("refresh_recovery_done=%b", refresh_recovery_done),
                2'd0, COMMAND_AUTO_REFRESH, 0);
        set_query(COMMAND_LOAD_MODE, 2'd0, 13'h022);
        check_query("LOAD MODE before tRFC", 1'b0, VIOL_T_RFC, 0);
        end_query();
        wait_cycles(6);
        #1;
        require(refresh_recovery_done === 1'b0,
                "refresh recovery remains low at tRFC-1", "low at age 6",
                $sformatf("refresh_recovery_done=%b", refresh_recovery_done),
                2'd0, COMMAND_AUTO_REFRESH, 6);
        set_query(COMMAND_LOAD_MODE, 2'd0, 13'h022);
        check_query("LOAD MODE before exact tRFC", 1'b0, VIOL_T_RFC, 6);
        end_query();
        wait_cycles(1);
        #1;
        require(refresh_recovery_done === 1'b1,
                "refresh recovery asserts at tRFC", "high at age 7",
                $sformatf("refresh_recovery_done=%b", refresh_recovery_done),
                2'd0, COMMAND_AUTO_REFRESH, 7);
        set_query(COMMAND_LOAD_MODE, 2'd0, 13'h022);
        check_query("LOAD MODE at tRFC", 1'b1, VIOL_NONE, 7);
        end_query();

        // tMRD boundary.
        accept_command(COMMAND_LOAD_MODE, 2'd0, 13'h022);
        set_query(COMMAND_ACTIVE, 2'd0, 13'd0);
        check_query("command before tMRD", 1'b0, VIOL_T_MRD, 0);
        end_query();
        wait_cycles(1);
        set_query(COMMAND_ACTIVE, 2'd0, 13'd0);
        check_query("command before exact tMRD", 1'b0, VIOL_T_MRD, 1);
        end_query();
        wait_cycles(1);
        set_query(COMMAND_ACTIVE, 2'd0, 13'd0);
        check_query("command at tMRD", 1'b1, VIOL_NONE, 2);
        end_query();

        // PRECHARGE ALL and independent banks.
        reset_dut("reset before multi-bank scenario");
        initialization_done = 1'b1;
        accept_command(COMMAND_ACTIVE, 2'd0, 13'd0);
        wait_cycles(2);
        accept_command(COMMAND_ACTIVE, 2'd1, 13'd0);
        wait_cycles(2);
        set_query(COMMAND_PRECHARGE, 2'd0, 13'h0400);
        check_query("PRECHARGE ALL rejected with bank timing violation",
                    1'b0, VIOL_T_RAS, 2);
        end_query();
        wait_cycles(3);
        set_query(COMMAND_PRECHARGE, 2'd0, 13'h0400);
        check_query("PRECHARGE ALL at all-bank tRAS boundary",
                    1'b1, VIOL_NONE, 7);
        end_query();
        accept_command(COMMAND_PRECHARGE, 2'd0, 13'h0400);

        // Independent bank tRCD behavior.
        accept_command(COMMAND_ACTIVE, 2'd3, 13'd0);
        wait_cycles(2);
        set_query(COMMAND_READ, 2'd3, 13'd0);
        check_query("bank 3 independent READ at tRCD", 1'b1, VIOL_NONE, 2);
        end_query();

        // Stalled query and reset during wait.
        reset_dut("reset during timing wait clears history");
        initialization_done = 1'b1;
        accept_command(COMMAND_ACTIVE, 2'd1, 13'd0);
        set_query(COMMAND_ACTIVE, 2'd1, 13'd0);
        check_query("held query remains rejected for already-active bank",
                    1'b0, VIOL_BANK_ALREADY_ACTIVE, 0);
        end_query();
        reset_dut("reset mid wait and reinitialize state");
        initialization_done = 1'b1;
        set_query(COMMAND_ACTIVE, 2'd1, 13'd0);
        check_query("reset clears active-bank state", 1'b1, VIOL_NONE, 0);
        end_query();

        // Refresh-deadline service commands must remain possible.
        // Drive the deadline counter to its configured threshold through clocking.
        reset_dut("reset before refresh-deadline service scenario");
        initialization_done = 1'b1;
        wait_cycles(TREFI_CYCLES + 1);
        set_query(COMMAND_PRECHARGE, 2'd0, 13'h0400);
        check_query("PRECHARGE ALL remains available when refresh is due",
                    1'b1, VIOL_NONE, TREFI_CYCLES + 1);
        end_query();
        accept_command(COMMAND_PRECHARGE, 2'd0, 13'h0400);
        wait_cycles(2);
        set_query(COMMAND_AUTO_REFRESH, 2'd0, 13'd0);
        check_query("AUTO REFRESH remains available when refresh is due",
                    1'b1, VIOL_NONE, TREFI_CYCLES + 1);
        end_query();
        accept_command(COMMAND_AUTO_REFRESH, 2'd0, 13'd0);

        // Per-bank tRAS maximum warning and deadline boundaries. Bank 1 is
        // activated two cycles after bank 0 so the status must remain
        // independent even while both banks approach their limits.
        reset_dut("reset before tRAS maximum status scenario");
        initialization_done = 1'b1;
        accept_command(COMMAND_ACTIVE, 2'd0, 13'd0);
        wait_cycles(TRRD_CYCLES);
        accept_command(COMMAND_ACTIVE, 2'd1, 13'd0);
        wait_tras_max_age(2'd0, TRAS_WARNING_AGE_TB - 1);
        require(bank_tras_max_warning === 4'b0000 &&
                bank_tras_max_deadline === 4'b0000,
                "tRAS warning is low one cycle before its 32-cycle lead boundary",
                "warning=0 deadline=0",
                $sformatf("warning=%b deadline=%b", bank_tras_max_warning,
                          bank_tras_max_deadline),
                2'd0, COMMAND_ACTIVE, TRAS_WARNING_AGE_TB - 1);
        wait_tras_max_age(2'd0, TRAS_WARNING_AGE_TB);
        require(bank_tras_max_warning === 4'b0001 &&
                bank_tras_max_deadline === 4'b0000,
                "bank 0 warning asserts at age 11,968 independently",
                "warning=0001 deadline=0000",
                $sformatf("warning=%b deadline=%b", bank_tras_max_warning,
                          bank_tras_max_deadline),
                2'd0, COMMAND_ACTIVE, TRAS_WARNING_AGE_TB);
        wait_tras_max_age(2'd1, TRAS_WARNING_AGE_TB);
        require(bank_tras_max_warning === 4'b0011 &&
                bank_tras_max_deadline === 4'b0000,
                "bank 1 warning asserts at its own age boundary",
                "warning=0011 deadline=0000",
                $sformatf("warning=%b deadline=%b", bank_tras_max_warning,
                          bank_tras_max_deadline),
                2'd1, COMMAND_ACTIVE, TRAS_WARNING_AGE_TB);
        wait_tras_max_age(2'd0, TRAS_MAX_CYCLES_TB);
        require(bank_tras_max_warning === 4'b0011 &&
                bank_tras_max_deadline === 4'b0001,
                "bank 0 deadline asserts at age 12,000 before bank 1",
                "warning=0011 deadline=0001",
                $sformatf("warning=%b deadline=%b", bank_tras_max_warning,
                          bank_tras_max_deadline),
                2'd0, COMMAND_ACTIVE, TRAS_MAX_CYCLES_TB);
        wait_tras_max_age(2'd1, TRAS_MAX_CYCLES_TB);
        require(bank_tras_max_deadline === 4'b0011,
                "both bank deadlines assert independently at 12,000 cycles",
                "deadline=0011",
                $sformatf("deadline=%b", bank_tras_max_deadline),
                2'd1, COMMAND_ACTIVE, TRAS_MAX_CYCLES_TB);
        set_query(COMMAND_PRECHARGE, 2'd0, 13'h0400);
        check_query("PRECHARGE ALL remains legal at tRAS maximum deadline",
                    1'b1, VIOL_NONE, TRAS_MAX_CYCLES_TB);
        end_query();
        accept_command(COMMAND_PRECHARGE, 2'd0, 13'h0400);
        #1;
        require(bank_tras_max_warning === 4'b0000 &&
                bank_tras_max_deadline === 4'b0000,
                "accepted PRECHARGE ALL clears all tRAS maximum status",
                "warning=0000 deadline=0000",
                $sformatf("warning=%b deadline=%b", bank_tras_max_warning,
                          bank_tras_max_deadline),
                2'd0, COMMAND_PRECHARGE, 0);

        // Independent randomized accepted-command sequences.
        for (random_index = 0; random_index < RANDOM_COUNT; random_index = random_index + 1) begin
            random_state = xorshift32(random_state);
            random_word = random_state;
            random_bank = random_word[1:0];
            random_address = random_word[14:2];
            command_choice = random_word[17:15];

            case (command_choice)
                0: random_command = COMMAND_ACTIVE;
                1: random_command = COMMAND_READ;
                2: random_command = COMMAND_WRITE;
                3: random_command = COMMAND_PRECHARGE;
                4: random_command = COMMAND_AUTO_REFRESH;
                5: random_command = COMMAND_LOAD_MODE;
                6: random_command = COMMAND_NOP;
                default: random_command = COMMAND_BURST_TERM;
            endcase

            @(negedge clk);
            query_valid = 1'b1;
            proposed_command = random_command;
            proposed_bank = random_bank;
            proposed_address = random_address;
            #1;

            ref_code = reference_allowed(random_command, random_bank, random_address);
            require(command_allowed === (ref_code == VIOL_NONE),
                    $sformatf("random event %0d: legality", random_index),
                    ref_code == VIOL_NONE ? "allowed" : "rejected",
                    command_allowed ? "allowed" : "rejected",
                    random_bank, random_command, elapsed_since(0));

            if (ref_code == VIOL_NONE && (random_word & 32'h3) != 32'd0) begin
                command_accepted = 1'b1;
                accepted_command = random_command;
                accepted_bank = random_bank;
                accepted_address = random_address;
            end

            if (random_command == COMMAND_WRITE && command_accepted) begin
                write_burst_complete = ((random_word[25]) == 1'b1);
                write_burst_bank = random_bank;
            end

            @(posedge clk);
            #1;
            @(negedge clk);
            command_accepted = 1'b0;
            accepted_command = COMMAND_NOP;
            write_burst_complete = 1'b0;
            query_valid = 1'b0;
        end

        require(failure_count == 0,
                "phase 5 completed", "0 failures", $sformatf("%0d failures", failure_count),
                2'd0, COMMAND_NOP, cycle_count);

        $display("PASS: SDRAM timing controller tests completed: %0d checks, %0d random events",
                 check_count, RANDOM_COUNT);
        $finish;
    end

    always @(posedge clk) begin
        if (query_valid && command_allowed && timing_violation)
            $fatal(1, "ASSERTION: allowed and violated simultaneously");
    end

endmodule
