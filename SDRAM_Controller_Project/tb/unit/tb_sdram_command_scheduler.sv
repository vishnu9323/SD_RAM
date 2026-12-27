`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

module tb_sdram_command_scheduler;
    localparam integer CLOCK_PERIOD_NS = 10;
    localparam logic [3:0] SCH_ARBITRATE          = 4'd0;
    localparam logic [3:0] SCH_COMMAND_PRESENT    = 4'd1;
    localparam logic [3:0] SCH_HOST_CLASSIFY      = 4'd2;
    localparam logic [3:0] SCH_HOST_PRE_QUERY     = 4'd3;
    localparam logic [3:0] SCH_HOST_ACTIVE_QUERY  = 4'd4;
    localparam logic [3:0] SCH_HOST_COLUMN_QUERY  = 4'd5;
    localparam logic [3:0] SCH_DP_START           = 4'd6;
    localparam logic [3:0] SCH_DP_WAIT            = 4'd7;
    localparam logic [3:0] SCH_HOST_RESPONSE      = 4'd8;
    localparam logic [3:0] SCH_REFRESH_PRE_QUERY  = 4'd9;
    localparam logic [3:0] SCH_REFRESH_BANK_SCAN  = 4'd10;
    localparam logic [3:0] SCH_REFRESH_WAIT_IDLE  = 4'd11;
    localparam logic [3:0] SCH_REFRESH_AUTO_QUERY = 4'd12;
    localparam logic [3:0] SCH_REFRESH_RECOVERY   = 4'd13;
    localparam logic [3:0] SCH_TRAS_PRE_QUERY     = 4'd14;

    logic clk;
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
    logic dp_busy;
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

    integer check_count;
    integer command_fire_count;
    integer init_fire_count;
    integer auto_refresh_count;
    integer host_column_count;
    integer refresh_done_pulse_count;
    logic [SDRAM_BANK_COUNT-1:0] fallback_banks_seen;
    logic previous_stall;
    sdram_command_t previous_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] previous_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] previous_address;
    logic [15:0] random_state;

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
        .dp_desc_ready(1'b1),
        .dp_start_valid(dp_start_valid),
        .dp_start_ready(dp_start_ready),
        .dp_busy(dp_busy),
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

    initial begin
        clk = 1'b0;
        forever #(CLOCK_PERIOD_NS/2) clk = ~clk;
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            dp_busy <= 1'b0;
        else if (dp_done)
            dp_busy <= 1'b0;
        else if (dp_start_valid && dp_start_ready)
            dp_busy <= 1'b1;
    end

    always @(posedge clk) begin
        if (!reset_n) begin
            previous_stall <= 1'b0;
        end else begin
            if (previous_stall) begin
                if (!cmd_valid || cmd_command !== previous_command ||
                    cmd_bank !== previous_bank || cmd_address !== previous_address) begin
                    $display("FAIL: command changed or valid dropped during backpressure");
                    $fatal(1, "COMMAND_STABILITY_FAILURE");
                end
            end

            previous_stall <= cmd_valid && !cmd_ready;
            if (cmd_valid && !cmd_ready) begin
                previous_command <= cmd_command;
                previous_bank <= cmd_bank;
                previous_address <= cmd_address;
            end

            if (cmd_valid && cmd_ready) begin
                command_fire_count = command_fire_count + 1;
                if (dut.pending_action == 4'd1) begin
                    init_fire_count = init_fire_count + 1;
                end else begin
                    if (!dut.timing_query_valid || !dut.timing_command_allowed) begin
                        $display("FAIL: accepted command lacks Phase 5 approval: cmd=%0d code=%0d state=%0d",
                                 cmd_command, violation_code, scheduler_state);
                        $fatal(1, "COMMAND_WITHOUT_TIMING_APPROVAL");
                    end
                    if (cmd_command == COMMAND_AUTO_REFRESH)
                        auto_refresh_count = auto_refresh_count + 1;
                    if (cmd_command == COMMAND_READ || cmd_command == COMMAND_WRITE)
                        host_column_count = host_column_count + 1;
                end
            end

            if (init_cmd_ready && !cmd_valid) begin
                $display("FAIL: init_cmd_ready asserted without command valid");
                $fatal(1, "INIT_READY_WITHOUT_VALID");
            end

            if (refresh_service_done)
                refresh_done_pulse_count = refresh_done_pulse_count + 1;

            if (scheduler_state == SCH_REFRESH_BANK_SCAN)
                fallback_banks_seen[dut.scan_bank] = 1'b1;

        end
    end

    function automatic logic [HOST_ADDRESS_WIDTH-1:0] pack_address(
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] bank,
        input logic [SDRAM_ROW_ADDR_WIDTH-1:0] row,
        input logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] column
    );
        pack_address = {bank, row, column};
    endfunction

    function automatic logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] aligned_column(
        input logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] column
    );
        aligned_column = {column[SDRAM_COLUMN_ADDR_WIDTH-1:2], 2'b00};
    endfunction

    task automatic require(input logic condition, input string message);
        begin
            check_count = check_count + 1;
            if (condition !== 1'b1) begin
                $display("FAIL [check %0d at %0t]: %s", check_count, $time, message);
                $fatal(1, "PHASE6_SCHEDULER_TEST_FAILED");
            end
        end
    endtask

    task automatic tick;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    task automatic wait_state(input logic [3:0] target, input integer limit);
        integer elapsed;
        begin
            elapsed = 0;
            $display("WAIT_STATE target=%0d start=%0d refresh_pending=%0d response_valid=%0d host_active=%0d",
                     target, scheduler_state, dut.refresh_pending,
                     host_response.response_valid, dut.host_active);
            while (scheduler_state !== target && elapsed < limit) begin
                tick();
                elapsed = elapsed + 1;
            end
            require(scheduler_state === target,
                    $sformatf("state %0d reached within %0d cycles (current %0d)",
                              target, limit, scheduler_state));
        end
    endtask

    task automatic send_init_command(
        input sdram_command_t command,
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] bank,
        input logic [SDRAM_ADDR_PIN_WIDTH-1:0] address,
        input integer stall_cycles
    );
        integer elapsed;
        integer before_fire;
        begin
            @(negedge clk);
            init_cmd_valid = 1'b1;
            init_command = command;
            init_bank = bank;
            init_address = address;
            cmd_ready = 1'b0;

            wait_state(SCH_COMMAND_PRESENT, 5);
            require(init_cmd_ready === 1'b0,
                    "initialization ready remains low before downstream acceptance");
            require(cmd_valid && cmd_command === command && cmd_bank === bank &&
                    cmd_address === address,
                    "initialization payload is registered before presentation");
            before_fire = command_fire_count;
            repeat (stall_cycles) begin
                tick();
                require(cmd_valid && cmd_command === command && cmd_bank === bank &&
                        cmd_address === address,
                        "initialization command remains stable under backpressure");
                require(init_cmd_ready === 1'b0,
                        "initialization ready is not asserted during a stall");
            end

            @(negedge clk);
            cmd_ready = 1'b1;
            #1;
            require(init_cmd_ready === 1'b1,
                    "initialization ready coincides with command fire");
            @(posedge clk);
            #1;
            require(command_fire_count == before_fire + 1,
                    "one initialization command is accepted exactly once");
            require(scheduler_state === SCH_ARBITRATE,
                    "initialization command advances only after acceptance");
            @(negedge clk);
            cmd_ready = 1'b0;
            init_cmd_valid = 1'b0;
            init_command = COMMAND_NOP;
            init_bank = '0;
            init_address = '0;
        end
    endtask

    task automatic send_host_request(
        input logic read_not_write,
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] bank,
        input logic [SDRAM_ROW_ADDR_WIDTH-1:0] row,
        input logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] column,
        input logic [HOST_WRITE_DATA_WIDTH-1:0] write_data,
        input logic [HOST_WRITE_STROBE_WIDTH-1:0] write_strobe
    );
        integer elapsed;
        logic accepted;
        begin
            @(negedge clk);
            host_request.request_valid = 1'b1;
            host_request.read_not_write = read_not_write;
            host_request.address = pack_address(bank, row, aligned_column(column));
            host_request.write_data = write_data;
            host_request.write_strobe = write_strobe;
            host_request.response_ready = 1'b0;

            elapsed = 0;
            accepted = 1'b0;
            while (!accepted && elapsed < 100) begin
                @(posedge clk);
                accepted = host_request.request_valid && host_response.request_ready;
                #1;
                elapsed = elapsed + 1;
            end
            require(accepted, "host request handshakes within 100 cycles");
            @(negedge clk);
            host_request.request_valid = 1'b0;
            require(dut.host_active === 1'b1,
                    "accepted host request is stored as the one outstanding request");
        end
    endtask

    task automatic accept_expected_command(
        input sdram_command_t expected_command,
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] expected_bank,
        input logic [SDRAM_ADDR_PIN_WIDTH-1:0] expected_address,
        input integer stall_cycles,
        input integer gate_flip,
        input integer limit
    );
        integer elapsed;
        integer before_fire;
        logic saved_host_gate;
        logic saved_maintenance_gate;
        logic [SDRAM_BANK_COUNT-1:0] active_before;
        logic [SDRAM_ADDR_PIN_WIDTH-1:0] normalized_address;
        begin
            saved_host_gate = host_timing_approved;
            saved_maintenance_gate = maintenance_timing_approved;
            normalized_address = expected_address;
            if ((expected_command == COMMAND_READ) ||
                (expected_command == COMMAND_WRITE))
                normalized_address = {4'b0000,
                    aligned_column(expected_address[SDRAM_COLUMN_ADDR_WIDTH-1:0])};
            if ((expected_command == COMMAND_READ) ||
                (expected_command == COMMAND_WRITE)) begin
                wait (dp_start_valid === 1'b1);
                require(dp_bank === expected_bank &&
                        dp_column === normalized_address[SDRAM_COLUMN_ADDR_WIDTH-1:0],
                        "pre-armed descriptor matches the requested column command");
                @(negedge clk);
                dp_start_ready = 1'b1;
                tick();
                @(negedge clk);
                dp_start_ready = 1'b0;
            end
            cmd_ready = 1'b0;
            elapsed = 0;
            while (!cmd_valid && elapsed < limit) begin
                tick();
                elapsed = elapsed + 1;
            end
            require(cmd_valid,
                    $sformatf("command %0d becomes valid within %0d cycles",
                              expected_command, limit));
            require(cmd_command === expected_command && cmd_bank === expected_bank &&
                    cmd_address === normalized_address,
                    $sformatf("expected command %0d bank %0d address %h, got %0d/%0d/%h",
                              expected_command, expected_bank, normalized_address,
                              cmd_command, cmd_bank, cmd_address));
            before_fire = command_fire_count;
            active_before = dut.bank_active_vector;

            if (gate_flip == 1)
                host_timing_approved = 1'b0;
            else if (gate_flip == 2)
                maintenance_timing_approved = 1'b0;

            repeat (stall_cycles) begin
                tick();
                require(cmd_valid && cmd_command === expected_command &&
                        cmd_bank === expected_bank && cmd_address === normalized_address,
                        "registered command payload stays stable while cmd_ready is low");
                require(dut.bank_active_vector === active_before,
                        "Phase 4 bank state does not change before command acceptance");
                require(command_fire_count == before_fire,
                        "stalled command is neither accepted nor duplicated");
            end

            @(negedge clk);
            cmd_ready = 1'b1;
            #1;
            require(cmd_valid && cmd_command === expected_command &&
                    cmd_bank === expected_bank && cmd_address === normalized_address,
                    "locked command remains present when ready rises");
            @(posedge clk);
            #1;
            require(command_fire_count == before_fire + 1,
                    "command is accepted exactly once on the handshake");
            require(scheduler_state !== SCH_COMMAND_PRESENT,
                    "command-present state advances on the accepted handshake");
            @(negedge clk);
            cmd_ready = 1'b0;
            if (gate_flip == 1)
                host_timing_approved = saved_host_gate;
            else if (gate_flip == 2)
                maintenance_timing_approved = saved_maintenance_gate;
        end
    endtask

    task automatic start_refresh_request;
        logic accepted;
        begin
            @(negedge clk);
            refresh_req_valid = 1'b1;
            #1;
            require(refresh_req_ready === 1'b1,
                    "refresh source can submit while host work is active");
            @(posedge clk);
            accepted = refresh_req_valid && refresh_req_ready;
            #1;
            require(accepted && dut.refresh_pending,
                    "refresh request is latched once on its handshake");
            @(negedge clk);
            refresh_req_valid = 1'b0;
        end
    endtask

    task automatic finish_datapath(
        input logic expect_write,
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] expected_bank,
        input logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] expected_column,
        input logic [HOST_WRITE_DATA_WIDTH-1:0] expected_write_data,
        input logic [HOST_WRITE_STROBE_WIDTH-1:0] expected_strobe,
        input logic [HOST_READ_DATA_WIDTH-1:0] response_data_value,
        input logic response_error_value,
        input integer start_stall_cycles,
        input integer completion_delay,
        input logic request_refresh
    );
        integer before_done;
        begin
            wait_state(SCH_DP_WAIT, 100);
            require(dp_busy && !dp_start_valid &&
                    dp_is_write === expect_write && dp_bank === expected_bank &&
                    dp_column === aligned_column(expected_column),
                    "datapath start carries captured direction, bank, and column");
            if (expect_write)
                require(dp_write_data === expected_write_data &&
                        dp_write_strobe === expected_strobe,
                        "datapath preserves the full 64-bit write payload and 8-bit strobe");

            repeat (start_stall_cycles) begin
                tick();
                require(dp_busy && dp_bank === expected_bank &&
                        dp_column === aligned_column(expected_column),
                        "datapath descriptor remains active during completion wait");
                if (expect_write)
                    require(dp_write_data === expected_write_data &&
                            dp_write_strobe === expected_strobe,
                            "write payload remains stable during start backpressure");
            end

            if (expect_write) begin
                dp_write_burst_complete = 1'b1;
                tick();
                @(negedge clk);
                dp_write_burst_complete = 1'b0;
            end

            if (request_refresh)
                start_refresh_request();

            repeat (completion_delay)
                tick();

            before_done = command_fire_count;
            dp_read_data = response_data_value;
            dp_error = response_error_value;
            dp_done = 1'b1;
            tick();
            require(host_response.response_valid === 1'b1,
                    "host response follows full datapath completion");
            if (expect_write) begin
                require(host_response.read_data === '0 &&
                        host_response.error_status === response_error_value,
                        "WRITE response returns zero data and preserves datapath error status");
            end else begin
                if (response_error_value) begin
                    require(host_response.read_data === '0 &&
                            host_response.error_status === 1'b1,
                            "errored READ response returns zero data");
                end else begin
                    require(host_response.read_data === response_data_value &&
                            host_response.error_status === 1'b0,
                            "successful READ response preserves datapath data");
                end
            end
            require(command_fire_count == before_done,
                    "datapath completion does not create an extra SDRAM command");
            @(negedge clk);
            dp_done = 1'b0;

            repeat (2) begin
                tick();
                if (expect_write) begin
                    require(host_response.response_valid &&
                            host_response.read_data === '0 &&
                            host_response.error_status === response_error_value,
                            "WRITE response fields stay stable under host response backpressure");
                end else begin
                    if (response_error_value) begin
                        require(host_response.response_valid &&
                                host_response.read_data === '0 &&
                                host_response.error_status === 1'b1,
                                "errored READ response fields stay stable under backpressure");
                    end else begin
                        require(host_response.response_valid &&
                                host_response.read_data === response_data_value &&
                                host_response.error_status === 1'b0,
                                "successful READ response fields stay stable under backpressure");
                    end
                end
            end

            @(negedge clk);
            host_request.response_ready = 1'b1;
            tick();
            require(dut.host_active === 1'b0,
                    "host response handshake releases the outstanding host request");
            @(negedge clk);
            host_request.response_ready = 1'b0;
        end
    endtask

    task automatic service_commands_to_dp_start(input integer max_cycles);
        integer elapsed;
        integer stall;
        sdram_command_t observed_command;
        logic [SDRAM_BANK_ADDR_WIDTH-1:0] observed_bank;
        logic [SDRAM_ADDR_PIN_WIDTH-1:0] observed_address;
        begin
            elapsed = 0;
            while (scheduler_state != SCH_DP_START && elapsed < max_cycles) begin
                if (cmd_valid) begin
                    observed_command = cmd_command;
                    observed_bank = cmd_bank;
                    observed_address = cmd_address;
                    random_state = {random_state[14:0],
                                    random_state[15] ^ random_state[13] ^
                                    random_state[12] ^ random_state[10]};
                    stall = random_state[1:0];
                    accept_expected_command(observed_command, observed_bank,
                                            observed_address, stall, 0, max_cycles);
                end else begin
                    tick();
                end
                elapsed = elapsed + 1;
            end
            require(scheduler_state === SCH_DP_START,
                    "host command sequence reaches datapath start within its bound");
            accept_expected_command(dp_is_write ? COMMAND_WRITE : COMMAND_READ,
                                    dp_bank, {4'b0000, dp_column}, 0, 0,
                                    max_cycles);
        end
    endtask

    task automatic complete_refresh_recovery(input integer expected_pulses);
        integer cycle;
        begin
            wait_state(SCH_REFRESH_RECOVERY, 50);
            require(dut.timing_refresh_recovery_done === 1'b0,
                    "Phase 5 refresh recovery is low immediately after AUTO REFRESH");
            require(refresh_service_done === 1'b0,
                    "refresh service is not reported before tRFC completes");
            for (cycle = 1; cycle < TRFC_CYCLES; cycle = cycle + 1) begin
                tick();
                require(dut.timing_refresh_recovery_done === 1'b0 &&
                        refresh_service_done === 1'b0,
                        "tRFC status and service pulse stay low before the boundary");
            end
            tick();
            require(dut.timing_refresh_recovery_done === 1'b1 &&
                    refresh_service_done === 1'b0,
                    "Phase 5 tRFC status asserts at its exact boundary");
            tick();
            require(refresh_service_done === 1'b1 &&
                    ((dut.host_active && scheduler_state === SCH_HOST_CLASSIFY) ||
                     (!dut.host_active && scheduler_state === SCH_ARBITRATE)),
                    "scheduler reports refresh only after Phase 5 recovery completes");
            tick();
            require(refresh_service_done === 1'b0,
                    "refresh service completion is a one-cycle pulse");
            require(refresh_done_pulse_count === expected_pulses,
                    $sformatf("exactly %0d refresh service completion pulse(s) are observed",
                              expected_pulses));
        end
    endtask

    integer operation;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] random_bank;
    logic [SDRAM_ROW_ADDR_WIDTH-1:0] random_row;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] random_column;
    logic random_read;
    logic [HOST_WRITE_DATA_WIDTH-1:0] random_write_data;
    logic [HOST_WRITE_STROBE_WIDTH-1:0] random_strobe;
    logic [HOST_READ_DATA_WIDTH-1:0] random_read_data;
    integer random_stall;

    initial begin
        $dumpfile("sim/waveforms/phase6_command_scheduler.vcd");
        $dumpvars(0, tb_sdram_command_scheduler);

        check_count = 0;
        command_fire_count = 0;
        init_fire_count = 0;
        auto_refresh_count = 0;
        host_column_count = 0;
        refresh_done_pulse_count = 0;
        fallback_banks_seen = '0;
        previous_stall = 1'b0;
        random_state = 16'hACE1;

        host_request = '0;
        initialization_done = 1'b0;
        init_cmd_valid = 1'b0;
        init_command = COMMAND_NOP;
        init_bank = '0;
        init_address = '0;
        host_timing_approved = 1'b0;
        refresh_timing_approved = 1'b0;
        maintenance_timing_approved = 1'b1;
        refresh_req_valid = 1'b0;
        cmd_ready = 1'b0;
        dp_start_ready = 1'b0;
        dp_done = 1'b0;
        dp_read_data = '0;
        dp_error = 1'b0;
        dp_write_burst_complete = 1'b0;
        reset_n = 1'b0;

        repeat (2) tick();
        require(host_response.request_ready === 1'b0,
                "host admission is blocked before initialization");
        require(cmd_valid === 1'b0 && refresh_service_done === 1'b0,
                "reset clears command and refresh completion outputs");
        @(negedge clk);
        reset_n = 1'b1;

        // Initialization priority and registered payload under downstream stall.
        @(negedge clk);
        host_request.request_valid = 1'b1;
        host_request.read_not_write = 1'b1;
        host_request.address = pack_address(2'd3, 13'h0100, 9'h012);
        host_request.response_ready = 1'b0;
        require(host_response.request_ready === 1'b0,
                "host request is blocked while initialization is incomplete");
        send_init_command(COMMAND_PRECHARGE, 2'd0, 13'h0400, 3);
        require(init_fire_count === 1,
                "the initialization command is not lost or duplicated");
        require(host_request.request_valid === 1'b1 &&
                host_response.request_ready === 1'b0,
                "unaccepted host request remains held through initialization");
        @(negedge clk);
        host_request.request_valid = 1'b0;
        initialization_done = 1'b1;
        host_timing_approved = 1'b1;
        refresh_timing_approved = 1'b0;
        repeat (TRP_CYCLES) tick();

        // Row miss: ACTIVE then READ, with timing approval changing during stall.
        send_host_request(1'b1, 2'd0, 13'h0010, 9'h003,
                          64'h0123_4567_89AB_CDEF, 8'hFF);
        wait_state(SCH_HOST_ACTIVE_QUERY, 10);
        accept_expected_command(COMMAND_ACTIVE, 2'd0, 13'h0010, 3, 1, 50);
        wait_state(SCH_HOST_COLUMN_QUERY, 20);
        accept_expected_command(COMMAND_READ, 2'd0, 13'h0003, 2, 0, 50);
        finish_datapath(1'b0, 2'd0, 9'h003, '0, '0,
                        64'h0123_4567_89AB_CDEF, 1'b0, 2, 2, 1'b0);

        // Row hit: no PRECHARGE or ACTIVE is required.
        begin : row_hit_check
            integer before_columns;
            integer before_commands;
            before_columns = host_column_count;
            before_commands = command_fire_count;
            send_host_request(1'b1, 2'd0, 13'h0010, 9'h004,
                              64'h0, 8'h00);
            wait_state(SCH_HOST_COLUMN_QUERY, 10);
            accept_expected_command(COMMAND_READ, 2'd0, 13'h0004, 1, 0, 50);
            finish_datapath(1'b0, 2'd0, 9'h004, '0, '0,
                            64'hFEDC_BA98_7654_3210, 1'b0, 1, 1, 1'b0);
            require(host_column_count == before_columns + 1,
                    "row hit issues exactly one column command");
            require(command_fire_count == before_commands + 1,
                    "row hit does not issue PRECHARGE or ACTIVE");
        end

        // Row conflict: PRECHARGE, tRP wait, ACTIVE, then a full-width WRITE.
        send_host_request(1'b0, 2'd0, 13'h0011, 9'h012,
                          64'hDEAD_BEEF_0123_4567, 8'hA5);
        wait_state(SCH_HOST_PRE_QUERY, 10);
        accept_expected_command(COMMAND_PRECHARGE, 2'd0, 13'h0000, 2, 0, 50);
        wait_state(SCH_HOST_ACTIVE_QUERY, 10);
        accept_expected_command(COMMAND_ACTIVE, 2'd0, 13'h0011, 1, 0, 50);
        wait_state(SCH_HOST_COLUMN_QUERY, 20);
        accept_expected_command(COMMAND_WRITE, 2'd0, 13'h0012, 2, 0, 50);
        finish_datapath(1'b1, 2'd0, 9'h012,
                        64'hDEAD_BEEF_0123_4567, 8'hA5,
                        64'h0BAD_F00D_7654_3210, 1'b0, 2, 1, 1'b0);

        // Refresh request arrives during host datapath work. Force a single
        // one-cycle bank-specific PRECHARGE ALL rejection to exercise the
        // single-bank fallback path; all fallback commands use real Phase 5
        // legality results.
        send_host_request(1'b1, 2'd0, 13'h0011, 9'h013,
                          64'h0, 8'h00);
        wait_state(SCH_HOST_COLUMN_QUERY, 20);
        accept_expected_command(COMMAND_READ, 2'd0, 13'h0013, 1, 0, 50);
        maintenance_timing_approved = 1'b0;
        finish_datapath(1'b0, 2'd0, 9'h013, '0, '0,
                        64'h55AA_55AA_A55A_A55A, 1'b0, 1, 1, 1'b1);
        require(dut.refresh_pending === 1'b1,
                "refresh remains pending until AUTO REFRESH and recovery finish");
        require(host_response.request_ready === 1'b0,
                "new host requests are blocked while refresh is pending");
        @(negedge clk);
        refresh_req_valid = 1'b1;
        #1;
        require(refresh_req_ready === 1'b0,
                "a second refresh request is backpressured while the first is pending");
        wait_state(SCH_REFRESH_PRE_QUERY, 20);
        force dut.timing_command_allowed = 1'b0;
        force dut.timing_code = VIOL_T_WR;
        maintenance_timing_approved = 1'b1;
        tick();
        release dut.timing_command_allowed;
        release dut.timing_code;
        require(scheduler_state === SCH_REFRESH_BANK_SCAN,
                "bank-specific PRECHARGE ALL violation selects fallback scan");
        accept_expected_command(COMMAND_PRECHARGE, 2'd0, 13'h0000, 2, 0, 100);
        require(fallback_banks_seen[0] === 1'b1,
                "refresh fallback inspects the active bank");
        wait_state(SCH_REFRESH_PRE_QUERY, 20);
        accept_expected_command(COMMAND_PRECHARGE, 2'd0, 13'h0400, 1, 0, 50);
        wait_state(SCH_REFRESH_AUTO_QUERY, 20);
        repeat (3) begin
            tick();
            require(cmd_valid === 1'b0 && scheduler_state === SCH_REFRESH_AUTO_QUERY,
                    "AUTO REFRESH waits for its separate approval gate");
        end
        refresh_timing_approved = 1'b1;
        accept_expected_command(COMMAND_AUTO_REFRESH, 2'd0, 13'h0000, 3, 0, 50);
        require(auto_refresh_count === 1,
                "one AUTO REFRESH is accepted after all banks are idle");
        complete_refresh_recovery(1);
        require(dut.refresh_pending === 1'b1 &&
                scheduler_state === SCH_REFRESH_PRE_QUERY,
                "held second refresh request is accepted as soon as the first completes");
        @(negedge clk);
        refresh_req_valid = 1'b0;
        refresh_timing_approved = 1'b0;
        wait_state(SCH_REFRESH_PRE_QUERY, 10);
        accept_expected_command(COMMAND_PRECHARGE, 2'd0, 13'h0400, 1, 0, 50);
        wait_state(SCH_REFRESH_AUTO_QUERY, 20);
        repeat (3) begin
            tick();
            require(cmd_valid === 1'b0 && scheduler_state === SCH_REFRESH_AUTO_QUERY,
                    "second AUTO REFRESH also waits for approval");
        end
        refresh_timing_approved = 1'b1;
        accept_expected_command(COMMAND_AUTO_REFRESH, 2'd0, 13'h0000, 1, 0, 50);
        complete_refresh_recovery(2);
        refresh_timing_approved = 1'b0;
        require(refresh_req_ready === 1'b1 && dut.refresh_pending === 1'b0,
                "refresh request source resumes after the queued request is serviced");

        // Leave two banks open, assert multiple tRAS warnings, and show that
        // maintenance can proceed with the host timing gate closed.
        send_host_request(1'b1, 2'd1, 13'h0020, 9'h020, '0, '0);
        wait_state(SCH_HOST_ACTIVE_QUERY, 10);
        accept_expected_command(COMMAND_ACTIVE, 2'd1, 13'h0020, 1, 0, 50);
        wait_state(SCH_HOST_COLUMN_QUERY, 20);
        accept_expected_command(COMMAND_READ, 2'd1, 13'h0020, 1, 0, 50);
        finish_datapath(1'b0, 2'd1, 9'h020, '0, '0,
                        64'h1111_2222_3333_4444, 1'b0, 1, 1, 1'b0);

        send_host_request(1'b1, 2'd2, 13'h0030, 9'h030, '0, '0);
        wait_state(SCH_HOST_ACTIVE_QUERY, 10);
        accept_expected_command(COMMAND_ACTIVE, 2'd2, 13'h0030, 1, 0, 50);
        wait_state(SCH_HOST_COLUMN_QUERY, 20);
        accept_expected_command(COMMAND_READ, 2'd2, 13'h0030, 1, 0, 50);
        finish_datapath(1'b0, 2'd2, 9'h030, '0, '0,
                        64'hAAAA_BBBB_CCCC_DDDD, 1'b0, 1, 1, 1'b0);

        @(negedge clk);
        host_request.request_valid = 1'b1;
        host_request.read_not_write = 1'b1;
        host_request.address = pack_address(2'd3, 13'h0040, 9'h040);
        force dut.tras_warning = 4'b0110;
        host_timing_approved = 1'b0;
        maintenance_timing_approved = 1'b1;
        #1;
        require(host_response.request_ready === 1'b0,
                "tRAS warning blocks new host admission");
        wait_state(SCH_TRAS_PRE_QUERY, 5);
        accept_expected_command(COMMAND_PRECHARGE, 2'd1, 13'h0000, 3, 2, 100);
        release dut.tras_warning;
        @(negedge clk);
        host_request.request_valid = 1'b0;
        require(command_fire_count > 0,
                "safety maintenance command is accepted through command_fire");
        require(dut.bank_active_vector[1] === 1'b0 &&
                dut.bank_active_vector[2] === 1'b1,
                "only the selected warned bank is precharged");

        // A late tREFI indication parks a host request that has not issued its
        // READ yet. The request must survive refresh and be reclassified from
        // Phase 4 state after recovery.
        host_timing_approved = 1'b1;
        refresh_timing_approved = 1'b1;
        send_host_request(1'b1, 2'd3, 13'h0055, 9'h155, '0, '0);
        wait_state(SCH_HOST_ACTIVE_QUERY, 10);
        force dut.timing_command_allowed = 1'b0;
        force dut.timing_code = VIOL_T_REF;
        start_refresh_request();
        release dut.timing_command_allowed;
        release dut.timing_code;
        require(scheduler_state === SCH_ARBITRATE && dut.host_active === 1'b1,
                "tREFI parks the accepted host request without dropping it");
        wait_state(SCH_REFRESH_PRE_QUERY, 10);
        tick();
        if (scheduler_state === SCH_REFRESH_BANK_SCAN) begin
            accept_expected_command(COMMAND_PRECHARGE, 2'd2, 13'h0000, 1, 0, 100);
            wait_state(SCH_REFRESH_PRE_QUERY, 20);
        end
        accept_expected_command(COMMAND_PRECHARGE, 2'd0, 13'h0400, 1, 0, 100);
        wait_state(SCH_REFRESH_AUTO_QUERY, 20);
        accept_expected_command(COMMAND_AUTO_REFRESH, 2'd0, 13'h0000, 1, 0, 100);
        complete_refresh_recovery(3);
        require(scheduler_state === SCH_HOST_ACTIVE_QUERY && dut.host_active === 1'b1,
                "parked host request is reclassified after refresh recovery");
        accept_expected_command(COMMAND_ACTIVE, 2'd3, 13'h0055, 1, 0, 100);
        wait_state(SCH_HOST_COLUMN_QUERY, 20);
        accept_expected_command(COMMAND_READ, 2'd3, 13'h0155, 1, 0, 100);
        finish_datapath(1'b0, 2'd3, 9'h155, '0, '0,
                        64'h1357_9BDF_2468_ACE0, 1'b0, 1, 1, 1'b0);

        // Reproducible randomized host traffic with randomized command stalls.
        for (operation = 0; operation < 20; operation = operation + 1) begin
            random_state = {random_state[14:0],
                            random_state[15] ^ random_state[13] ^
                            random_state[12] ^ random_state[10]};
            if (random_state == 16'h0000)
                random_state = 16'hACE1;
            random_bank = random_state[1:0];
            random_row = random_state[14:2];
            random_column = {random_state[7:0], random_state[8]};
            random_read = random_state[3];
            random_write_data = {4{random_state}};
            random_strobe = random_state[7:0];
            random_read_data = {random_state, ~random_state,
                                random_state ^ 16'h5A5A, random_state};
            random_stall = random_state[5:4];

            host_timing_approved = 1'b1;
            send_host_request(random_read, random_bank, random_row, random_column,
                              random_write_data, random_strobe);
            service_commands_to_dp_start(150);
            finish_datapath(!random_read, random_bank, random_column,
                            random_write_data, random_strobe, random_read_data,
                            random_state[9], random_stall, random_state[11:10], 1'b0);
        end

        // Reset a locked command and verify no stale command survives reset.
        send_host_request(1'b1, 2'd3, 13'h0555, 9'h155, '0, '0);
        begin : reset_while_stalled
            integer elapsed;
            elapsed = 0;
            cmd_ready = 1'b0;
            while (!cmd_valid && elapsed < 100) begin
                tick();
                elapsed = elapsed + 1;
            end
            require(cmd_valid, "a command is pending before reset-in-flight test");
            @(negedge clk);
            reset_n = 1'b0;
            #1;
            require(cmd_valid === 1'b0 && scheduler_state === SCH_ARBITRATE,
                    "reset clears a stalled command and returns the scheduler to idle");
            initialization_done = 1'b0;
            host_timing_approved = 1'b0;
            repeat (2) tick();
        end

        $display("PASS: Phase 6 scheduler tests completed: %0d checks, %0d commands, %0d host column commands, %0d AUTO REFRESH, %0d refresh completion pulse(s)",
                 check_count, command_fire_count, host_column_count,
                 auto_refresh_count, refresh_done_pulse_count);
        $finish;
    end

    initial begin
        #2_000_000;
        $display("FAIL: Phase 6 scheduler testbench timeout at %0t", $time);
        $fatal(1, "PHASE6_TESTBENCH_TIMEOUT");
    end
endmodule
