`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

module tb_sdram_scheduler_arch_audit;
    localparam logic [3:0] SCH_ARBITRATE      = 4'd0;
    localparam logic [3:0] SCH_COMMAND_PRESENT = 4'd1;
    localparam logic [3:0] SCH_DP_START       = 4'd6;
    localparam logic [3:0] SCH_DP_WAIT        = 4'd7;
    localparam logic [3:0] SCH_HOST_RESPONSE  = 4'd8;
    localparam logic [3:0] SCH_TRAS_PRE_QUERY = 4'd14;
    localparam integer TRAS_MAX_CYCLES_TB =
        (TRAS_MAX_NS * 1000 + TARGET_CLOCK_PERIOD_PS - 1) /
        TARGET_CLOCK_PERIOD_PS;
    localparam integer TRAS_WARNING_LEAD_CYCLES_TB = 32;

    logic clk = 1'b0;
    logic reset_n;
    host_request_t host_request;
    host_response_t host_response;
    logic initialization_done;
    logic init_cmd_valid;
    sdram_command_t init_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] init_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] init_address;
    logic init_cmd_ready;
    logic host_timing_approved;
    logic refresh_timing_approved;
    logic maintenance_timing_approved;
    logic refresh_req_valid;
    logic refresh_req_ready;
    logic refresh_service_done;
    logic cmd_valid;
    logic cmd_ready;
    sdram_command_t cmd_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] cmd_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] cmd_address;
    logic dp_start_valid;
    logic dp_start_ready;
    logic dp_is_write;
    logic [HOST_WRITE_DATA_WIDTH-1:0] dp_write_data;
    logic [HOST_WRITE_STROBE_WIDTH-1:0] dp_write_strobe;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_bank;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] dp_column;
    logic dp_done;
    logic [HOST_READ_DATA_WIDTH-1:0] dp_read_data;
    logic dp_error;
    logic dp_write_burst_complete;
    logic [3:0] scheduler_state;
    logic timing_violation;
    timing_violation_t violation_code;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] violation_bank;

    logic [3:0] forced_reset_state;
    integer check_count;
    integer state_index;
    integer elapsed;
    integer accepted_commands;
    sdram_command_t held_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] held_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] held_address;

    always #5 clk = ~clk;

    sdram_command_scheduler dut (
        .clk(clk),
        .reset_n(reset_n),
        .host_request(host_request),
        .host_response(host_response),
        .initialization_done(initialization_done),
        .init_cmd_valid(init_cmd_valid),
        .init_command(init_command),
        .init_bank(init_bank),
        .init_address(init_address),
        .init_cmd_ready(init_cmd_ready),
        .host_timing_approved(host_timing_approved),
        .refresh_timing_approved(refresh_timing_approved),
        .maintenance_timing_approved(maintenance_timing_approved),
        .refresh_req_valid(refresh_req_valid),
        .refresh_req_ready(refresh_req_ready),
        .refresh_service_done(refresh_service_done),
        .cmd_valid(cmd_valid),
        .cmd_ready(cmd_ready),
        .cmd_command(cmd_command),
        .cmd_bank(cmd_bank),
        .cmd_address(cmd_address),
        .dp_start_valid(dp_start_valid),
        .dp_start_ready(dp_start_ready),
        .dp_is_write(dp_is_write),
        .dp_write_data(dp_write_data),
        .dp_write_strobe(dp_write_strobe),
        .dp_bank(dp_bank),
        .dp_column(dp_column),
        .dp_done(dp_done),
        .dp_read_data(dp_read_data),
        .dp_error(dp_error),
        .dp_write_burst_complete(dp_write_burst_complete),
        .scheduler_state(scheduler_state),
        .timing_violation(timing_violation),
        .violation_code(violation_code),
        .violation_bank(violation_bank)
    );

    always @(posedge clk) begin
        if (reset_n && cmd_valid && cmd_ready)
            accepted_commands = accepted_commands + 1;
    end

    task automatic require(input logic condition, input string message);
        begin
            check_count = check_count + 1;
            if (condition !== 1'b1) begin
                $display("FAIL [audit check %0d at %0t]: %s",
                         check_count, $time, message);
                $fatal(1, "PHASE6_ARCH_AUDIT_FAILURE");
            end
        end
    endtask

    task automatic tick;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    task automatic wait_for_command(input sdram_command_t expected_command,
                                    input integer maximum_cycles);
        integer waited;
        begin
            waited = 0;
            while (!cmd_valid && waited < maximum_cycles) begin
                tick();
                waited = waited + 1;
            end
            require(cmd_valid && cmd_command === expected_command,
                    $sformatf("command %0d becomes valid within %0d cycles",
                              expected_command, maximum_cycles));
        end
    endtask

    initial begin
        $dumpfile("sim/waveforms/phase6_scheduler_arch_audit.vcd");
        $dumpvars(0, tb_sdram_scheduler_arch_audit);

        check_count = 0;
        accepted_commands = 0;
        reset_n = 1'b0;
        host_request = '0;
        initialization_done = 1'b0;
        init_cmd_valid = 1'b0;
        init_command = COMMAND_NOP;
        init_bank = '0;
        init_address = '0;
        host_timing_approved = 1'b0;
        refresh_timing_approved = 1'b0;
        maintenance_timing_approved = 1'b0;
        refresh_req_valid = 1'b0;
        cmd_ready = 1'b0;
        dp_start_ready = 1'b0;
        dp_done = 1'b0;
        dp_read_data = 64'hC001_CAFE_1357_9BDF;
        dp_error = 1'b0;
        dp_write_burst_complete = 1'b0;

        // Reset is asynchronous and state-independent. Deposit each encoded
        // FSM value only for this reset sweep; no timing behavior is overridden.
        repeat (2) tick();
        for (state_index = 0; state_index < 16; state_index = state_index + 1) begin
            @(negedge clk);
            reset_n = 1'b1;
            forced_reset_state = state_index[3:0];
            case (state_index)
                0: dut.state = dut.SCH_ARBITRATE;
                1: dut.state = dut.SCH_COMMAND_PRESENT;
                2: dut.state = dut.SCH_HOST_CLASSIFY;
                3: dut.state = dut.SCH_HOST_PRE_QUERY;
                4: dut.state = dut.SCH_HOST_ACTIVE_QUERY;
                5: dut.state = dut.SCH_HOST_COLUMN_QUERY;
                6: dut.state = dut.SCH_DP_START;
                7: dut.state = dut.SCH_DP_WAIT;
                8: dut.state = dut.SCH_HOST_RESPONSE;
                9: dut.state = dut.SCH_REFRESH_PRE_QUERY;
                10: dut.state = dut.SCH_REFRESH_BANK_SCAN;
                11: dut.state = dut.SCH_REFRESH_WAIT_IDLE;
                12: dut.state = dut.SCH_REFRESH_AUTO_QUERY;
                13: dut.state = dut.SCH_REFRESH_RECOVERY;
                14: dut.state = dut.SCH_TRAS_PRE_QUERY;
                default: dut.state = dut.SCH_RESERVED;
            endcase
            #1;
            require(scheduler_state === forced_reset_state,
                    "reset sweep reaches each encoded scheduler state");
            reset_n = 1'b0;
            #1;
            require(scheduler_state === SCH_ARBITRATE && cmd_valid === 1'b0 &&
                    host_response.response_valid === 1'b0 &&
                    refresh_service_done === 1'b0,
                    "asynchronous reset clears scheduler outputs from every state");
        end

        @(negedge clk);
        reset_n = 1'b1;
        initialization_done = 1'b1;
        host_timing_approved = 1'b1;

        // Accept a real ACTIVE and READ, then hold the external datapath in
        // DP_WAIT until the Phase 5 warning and deadline arise naturally.
        @(negedge clk);
        host_request.request_valid = 1'b1;
        host_request.read_not_write = 1'b1;
        host_request.address = {2'd0, 13'h0123, 9'h054};
        host_request.response_ready = 1'b0;
        tick();
        @(negedge clk);
        host_request.request_valid = 1'b0;
        cmd_ready = 1'b1;
        wait_for_command(COMMAND_ACTIVE, 10);
        tick();
        begin : wait_for_read_descriptor
            integer elapsed;
            elapsed = 0;
            while (scheduler_state !== SCH_DP_START && elapsed < 10) begin
                tick();
                elapsed = elapsed + 1;
            end
            require(scheduler_state === SCH_DP_START && dp_start_valid,
                    "READ descriptor is offered before the column command");
        end
        dp_start_ready = 1'b1;
        tick();
        @(negedge clk);
        dp_start_ready = 1'b0;
        wait_for_command(COMMAND_READ, 20);
        tick();
        require(scheduler_state === SCH_DP_WAIT,
                "accepted READ command starts the external transfer wait state");

        elapsed = 0;
        while (!dut.tras_warning[0] && elapsed < TRAS_MAX_CYCLES_TB + 2) begin
            tick();
            elapsed = elapsed + 1;
        end
        require(dut.tras_warning[0] === 1'b1,
                "Phase 5 generates the tRAS warning from its real ACTIVE age");
        require(dut.tras_age_vector[13:0] ===
                (TRAS_MAX_CYCLES_TB - 32),
                "real tRAS warning is asserted thirty-two cycles before the maximum");
        require(scheduler_state === SCH_DP_WAIT && dut.bank_active_vector[0],
                "scheduler does not interrupt a datapath stall at the warning");

        repeat (TRAS_WARNING_LEAD_CYCLES_TB + 1) tick();
        require(dut.tras_deadline[0] === 1'b1 &&
                scheduler_state === SCH_DP_WAIT && dut.bank_active_vector[0],
                "an unbounded datapath stall can pass tRAS maximum without unsafe PRECHARGE");

        @(negedge clk);
        dp_done = 1'b1;
        tick();
        @(negedge clk);
        dp_done = 1'b0;
        require(scheduler_state === SCH_ARBITRATE && host_response.response_valid,
                "datapath completion enters a decoupled response register");
        repeat (2) begin
            tick();
            require(host_response.response_valid &&
                    scheduler_state === SCH_TRAS_PRE_QUERY && !cmd_valid,
                    "response backpressure does not stop maintenance arbitration");
        end

        host_timing_approved = 1'b0;
        cmd_ready = 1'b0;
        require(scheduler_state === SCH_TRAS_PRE_QUERY && !cmd_valid,
                "maintenance approval blocks a real warning-driven PRECHARGE query");
        @(negedge clk);
        maintenance_timing_approved = 1'b1;
        wait_for_command(COMMAND_PRECHARGE, 5);
        require(scheduler_state === SCH_COMMAND_PRESENT && cmd_address[10] === 1'b0,
                "real tRAS maintenance selects a legal single-bank PRECHARGE");

        require(dut.bank_active_vector[0] === 1'b1,
                "Phase 4 remains active while maintenance command is stalled");
        maintenance_timing_approved = 1'b0;
        repeat (3) begin
            tick();
            require(cmd_valid && cmd_command === COMMAND_PRECHARGE &&
                    cmd_bank === 2'd0 && !cmd_address[10],
                    "maintenance approval changes do not corrupt a locked command");
        end
        held_command = cmd_command;
        held_bank = cmd_bank;
        held_address = cmd_address;
        @(negedge clk);
        maintenance_timing_approved = 1'b1;
        cmd_ready = 1'b1;
        #1;
        require(cmd_valid && cmd_command === held_command && cmd_bank === held_bank &&
                cmd_address === held_address,
                "approved maintenance command remains stable at release from backpressure");
        tick();
        require(!dut.bank_active_vector[0] && accepted_commands == 3,
                "one legal maintenance PRECHARGE updates Phase 4 exactly once");
        require(host_response.response_valid &&
                host_response.read_data === 64'hC001_CAFE_1357_9BDF,
                "maintenance progress preserves a response held by the host");
        @(negedge clk);
        host_request.response_ready = 1'b1;
        tick();
        @(negedge clk);
        host_request.response_ready = 1'b0;
        require(!host_response.response_valid,
                "host consumes the preserved response exactly once after maintenance");

        $display("PASS: Phase 6 scheduler architectural audit tests completed: %0d checks, 16 reset states, real tRAS warning age %0d, deadline stall covered",
                 check_count, TRAS_MAX_CYCLES_TB - 32);
        $finish;
    end

    initial begin
        #2_000_000;
        $display("FAIL: Phase 6 scheduler architectural audit timeout at %0t", $time);
        $fatal(1, "PHASE6_ARCH_AUDIT_TIMEOUT");
    end
endmodule
