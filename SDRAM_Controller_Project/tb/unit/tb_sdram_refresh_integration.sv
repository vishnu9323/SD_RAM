`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

module tb_sdram_refresh_integration;
    localparam int unsigned TEST_INTERVAL_CYCLES = TREFI_CYCLES;
    localparam logic [3:0] SCH_ARBITRATE          = 4'd0;
    localparam logic [3:0] SCH_HOST_ACTIVE_QUERY  = 4'd4;
    localparam logic [3:0] SCH_HOST_COLUMN_QUERY  = 4'd5;
    localparam logic [3:0] SCH_DP_START           = 4'd6;
    localparam logic [3:0] SCH_HOST_RESPONSE      = 4'd8;
    localparam logic [3:0] SCH_REFRESH_AUTO_QUERY = 4'd12;

    logic clk = 1'b0;
    logic reset_n;
    logic initialization_done;
    host_request_t host_request;
    host_response_t host_response;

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
    logic [3:0] scheduler_state;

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
    logic timing_violation;
    timing_violation_t violation_code;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] violation_bank;

    logic periodic_valid;
    logic [3:0] periodic_pending_count;
    logic periodic_overflow;
    logic auto_refresh_accepted;

    logic test_ready;
    logic test_service_done;
    logic test_init_done;
    logic test_valid;
    logic [2:0] test_pending_count;
    logic test_overflow;

    integer check_count;
    integer request_accept_count;
    integer auto_refresh_count;
    integer service_done_count;
    integer test_request_count;

    always #5 clk = ~clk;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            dp_busy <= 1'b0;
        else if (dp_done)
            dp_busy <= 1'b0;
        else if (dp_start_valid && dp_start_ready)
            dp_busy <= 1'b1;
    end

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
        .refresh_req_valid(periodic_valid),
        .refresh_req_ready(refresh_req_ready),
        .refresh_service_done(refresh_service_done),
        .cmd_valid(cmd_valid),
        .cmd_ready(cmd_ready),
        .cmd_command(cmd_command),
        .cmd_bank(cmd_bank),
        .cmd_address(cmd_address),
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

    sdram_periodic_refresh_controller #(
        .REFRESH_INTERVAL_CYCLES(TEST_INTERVAL_CYCLES),
        .PENDING_COUNT_WIDTH(4)
    ) periodic_refresh (
        .clk(clk),
        .reset_n(reset_n),
        .initialization_done(initialization_done),
        .refresh_req_valid(periodic_valid),
        .refresh_req_ready(refresh_req_ready),
        .refresh_service_done(refresh_service_done),
        .refresh_command_accepted(auto_refresh_accepted),
        .pending_request_count(periodic_pending_count),
        .refresh_request_overflow(periodic_overflow)
    );

    assign auto_refresh_accepted = cmd_valid && cmd_ready &&
                                   (cmd_command == COMMAND_AUTO_REFRESH);

    // An independent controlled-ready instance checks source-side backpressure
    // and queued interval accounting without altering the scheduler baseline.
    sdram_periodic_refresh_controller #(
        .REFRESH_INTERVAL_CYCLES(5),
        .PENDING_COUNT_WIDTH(3)
    ) backpressure_refresh (
        .clk(clk),
        .reset_n(reset_n),
        .initialization_done(test_init_done),
        .refresh_req_valid(test_valid),
        .refresh_req_ready(test_ready),
        .refresh_service_done(test_service_done),
        .refresh_command_accepted(1'b0),
        .pending_request_count(test_pending_count),
        .refresh_request_overflow(test_overflow)
    );

    always @(posedge clk) begin
        if (reset_n) begin
            if (periodic_valid && refresh_req_ready)
                request_accept_count = request_accept_count + 1;
            if (cmd_valid && cmd_ready && cmd_command == COMMAND_AUTO_REFRESH)
                auto_refresh_count = auto_refresh_count + 1;
            if (refresh_service_done)
                service_done_count = service_done_count + 1;
            if (test_valid && test_ready)
                test_request_count = test_request_count + 1;
        end
    end

    task automatic require(input logic condition, input string message);
        begin
            check_count = check_count + 1;
            if (condition !== 1'b1) begin
                $display("FAIL [refresh check %0d at %0t]: %s",
                         check_count, $time, message);
                $fatal(1, "PHASE6_REFRESH_INTEGRATION_FAILURE");
            end
        end
    endtask

    task automatic tick;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    task automatic wait_for_state(input logic [3:0] target,
                                  input integer maximum_cycles);
        integer elapsed;
        begin
            elapsed = 0;
            while (scheduler_state !== target && elapsed < maximum_cycles) begin
                tick();
                elapsed = elapsed + 1;
            end
            require(scheduler_state === target,
                    $sformatf("scheduler reaches state %0d within %0d cycles",
                              target, maximum_cycles));
        end
    endtask

    task automatic wait_for_count(input integer target,
                                  input integer maximum_cycles,
                                  input integer which_count);
        integer elapsed;
        begin
            elapsed = 0;
            while (((which_count == 0 && request_accept_count < target) ||
                    (which_count == 1 && auto_refresh_count < target) ||
                    (which_count == 2 && service_done_count < target)) &&
                   elapsed < maximum_cycles) begin
                tick();
                elapsed = elapsed + 1;
            end
            if (which_count == 0)
                require(request_accept_count >= target,
                        "periodic request handshake completes within its bound");
            else if (which_count == 1)
                require(auto_refresh_count >= target,
                        "AUTO REFRESH command completes within its bound");
            else
                require(service_done_count >= target,
                        "refresh service completion arrives within its bound");
        end
    endtask

    integer elapsed;
    integer count_before_stall;

    initial begin
        $dumpfile("sim/waveforms/phase6_refresh_integration.vcd");
        $dumpvars(0, tb_sdram_refresh_integration);

        check_count = 0;
        request_accept_count = 0;
        auto_refresh_count = 0;
        service_done_count = 0;
        test_request_count = 0;

        host_request = '0;
        reset_n = 1'b0;
        initialization_done = 1'b0;
        init_cmd_valid = 1'b0;
        init_command = COMMAND_NOP;
        init_bank = '0;
        init_address = '0;
        host_timing_approved = 1'b0;
        refresh_timing_approved = 1'b0;
        maintenance_timing_approved = 1'b1;
        cmd_ready = 1'b1;
        dp_start_ready = 1'b0;
        dp_done = 1'b0;
        dp_read_data = '0;
        dp_error = 1'b0;
        dp_write_burst_complete = 1'b0;
        test_ready = 1'b0;
        test_service_done = 1'b0;
        test_init_done = 1'b0;

        repeat (2) tick();
        require(periodic_valid === 1'b0 && test_valid === 1'b0,
                "reset clears both periodic refresh request sources");
        require(refresh_service_done === 1'b0,
                "reset clears scheduler refresh completion");

        @(negedge clk);
        reset_n = 1'b1;
        initialization_done = 1'b1;
        test_init_done = 1'b0;

        // Real scheduler integration: refresh approval remains closed after
        // the first due request, while later periodic intervals queue behind it.
        elapsed = 0;
        while (!periodic_valid && elapsed < TEST_INTERVAL_CYCLES + 3) begin
            tick();
            elapsed = elapsed + 1;
        end
        require(periodic_valid === 1'b1,
                "first periodic request is generated after the configured interval");
        tick();
        require(request_accept_count === 1 && periodic_refresh.request_inflight,
                "scheduler accepts exactly one periodic refresh request");
        wait_for_state(SCH_REFRESH_AUTO_QUERY, 10);
        require(cmd_valid === 1'b0 && refresh_req_ready === 1'b0,
                "closed AUTO REFRESH approval holds scheduler service pending");

        elapsed = 0;
        while (periodic_pending_count == 0 && elapsed < TEST_INTERVAL_CYCLES + 2) begin
            tick();
            elapsed = elapsed + 1;
        end
        require(periodic_pending_count == 1 && periodic_valid === 1'b0,
                "a later interval is queued without duplicating the in-flight request");
        require(periodic_overflow === 1'b0,
                "normal scheduler backpressure does not overflow the refresh queue");

        @(negedge clk);
        cmd_ready = 1'b0;
        refresh_timing_approved = 1'b1;
        elapsed = 0;
        while (!cmd_valid && elapsed < 10) begin
            tick();
            elapsed = elapsed + 1;
        end
        require(cmd_valid === 1'b1 && cmd_command === COMMAND_AUTO_REFRESH,
                "AUTO REFRESH becomes valid only after refresh approval");
        count_before_stall = auto_refresh_count;
        @(negedge clk);
        refresh_timing_approved = 1'b0;
        repeat (3) begin
            tick();
            require(cmd_valid && cmd_command === COMMAND_AUTO_REFRESH &&
                    cmd_bank === '0 && cmd_address === '0,
                    "approved AUTO REFRESH command stays stable through backpressure");
            require(auto_refresh_count == count_before_stall,
                    "stalled AUTO REFRESH is not accepted or counted early");
        end
        @(negedge clk);
        cmd_ready = 1'b1;
        tick();
        require(auto_refresh_count === 1,
                "locked AUTO REFRESH fires exactly once after approval drops");
        require(periodic_refresh.interval_age === '0,
                "refresh interval restarts on the actual AUTO REFRESH handshake");

        wait_for_count(1, TRFC_CYCLES + 5, 2);
        require(periodic_refresh.request_inflight === 1'b0,
                "refresh_service_done releases the in-flight request slot");
        wait_for_count(2, TEST_INTERVAL_CYCLES + 5, 0);
        require(periodic_refresh.request_inflight === 1'b1,
                "queued periodic request is accepted after prior service completes");
        wait_for_state(SCH_REFRESH_AUTO_QUERY, 10);

        @(negedge clk);
        cmd_ready = 1'b0;
        refresh_timing_approved = 1'b1;
        elapsed = 0;
        while (!cmd_valid && elapsed < 10) begin
            tick();
            elapsed = elapsed + 1;
        end
        require(cmd_valid && cmd_command === COMMAND_AUTO_REFRESH,
                "queued refresh is issued as a second real AUTO REFRESH");
        @(negedge clk);
        cmd_ready = 1'b1;
        tick();
        require(auto_refresh_count === 2,
                "two queued refresh intervals produce two accepted AUTO REFRESH commands");
        wait_for_count(2, TRFC_CYCLES + 5, 2);
        require(periodic_overflow === 1'b0,
                "repeated refresh service drains without losing queued intervals");

        // Hold an accepted host row-miss at Phase 5 until the real tREFI
        // boundary. The periodic source and Phase 5 deadline now coincide;
        // the scheduler must park and preserve the host request through refresh.
        @(negedge clk);
        host_timing_approved = 1'b1;
        host_request.request_valid = 1'b1;
        host_request.read_not_write = 1'b1;
        host_request.address = {2'd2, 13'h0234, 9'h154};
        host_request.response_ready = 1'b0;
        tick();
        require(dut.host_active === 1'b1,
                "host request is captured before normal timing approval closes");
        @(negedge clk);
        host_request.request_valid = 1'b0;
        host_timing_approved = 1'b0;
        wait_for_state(SCH_HOST_ACTIVE_QUERY, 10);
        wait_for_count(3, TEST_INTERVAL_CYCLES + 5, 0);
        wait_for_state(SCH_ARBITRATE, 5);
        require(dut.host_active === 1'b1 && dut.refresh_pending === 1'b1 &&
                dut.stored_host.address === {2'd2, 13'h0234, 9'h154},
                "real tREFI parks the accepted host request without losing its fields");
        wait_for_count(3, 20, 1);
        wait_for_count(3, TRFC_CYCLES + 5, 2);
        wait_for_state(SCH_HOST_ACTIVE_QUERY, 10);
        require(dut.host_active === 1'b1 &&
                dut.stored_host.address === {2'd2, 13'h0234, 9'h154},
                "host request is reclassified with its original address after refresh");
        repeat (3) begin
            tick();
            require(scheduler_state === SCH_HOST_ACTIVE_QUERY && !cmd_valid &&
                    dut.timing_command_allowed === 1'b1,
                    "normal host ACTIVE waits for host approval even when Phase 5 allows it");
        end

        @(negedge clk);
        host_timing_approved = 1'b1;
        cmd_ready = 1'b1;
        elapsed = 0;
        while (!cmd_valid && elapsed < 10) begin
            tick();
            elapsed = elapsed + 1;
        end
        require(cmd_valid && cmd_command === COMMAND_ACTIVE && cmd_bank === 2'd2,
                "preserved host request resumes with its required ACTIVE command");
        tick();
        wait_for_state(SCH_HOST_COLUMN_QUERY, 20);
        elapsed = 0;
        wait_for_state(SCH_DP_START, 20);
        require(dp_start_valid && dp_bank === 2'd2 && dp_column === 9'h154,
                "preserved host request offers the matching descriptor before READ");
        dp_start_ready = 1'b1;
        tick();
        @(negedge clk);
        dp_start_ready = 1'b0;
        elapsed = 0;
        while (!cmd_valid && elapsed < 20) begin
            tick();
            elapsed = elapsed + 1;
        end
        require(cmd_valid && cmd_command === COMMAND_READ && cmd_bank === 2'd2 &&
                cmd_address[SDRAM_COLUMN_ADDR_WIDTH-1:0] === 9'h154,
                "preserved host request resumes with its original aligned READ column");
        tick();
        dp_done = 1'b1;
        tick();
        @(negedge clk);
        dp_done = 1'b0;
        require(scheduler_state === SCH_ARBITRATE && host_response.response_valid,
                "resumed host operation completes into the decoupled response register");
        host_request.response_ready = 1'b1;
        tick();
        @(negedge clk);
        host_request.response_ready = 1'b0;
        require(scheduler_state === SCH_ARBITRATE,
                "preserved host operation returns to arbitration after its response");

        // Independently hold ready low for multiple intervals. The source must
        // keep valid asserted, count every due interval, and wait for service
        // completion before presenting another accepted request.
        test_init_done = 1'b1;
        elapsed = 0;
        while (!test_valid && elapsed < 7) begin
            tick();
            elapsed = elapsed + 1;
        end
        require(test_valid === 1'b1 && test_request_count === 0,
                "refresh valid is held while the controlled scheduler is not ready");
        repeat (11) tick();
        require(test_valid === 1'b1 && test_pending_count >= 2,
                "backpressure queues repeated refresh intervals without dropping valid");
        test_ready = 1'b1;
        tick();
        require(test_request_count === 1 && backpressure_refresh.request_inflight,
                "one backpressured request handshakes exactly once");
        test_ready = 1'b0;
        repeat (6) tick();
        require(test_valid === 1'b0 && test_pending_count >= 2,
                "no duplicate request is presented before service completion");
        test_service_done = 1'b1;
        tick();
        @(negedge clk);
        test_service_done = 1'b0;
        require(test_valid === 1'b1,
                "queued demand is presented after refresh_service_done");
        repeat (2) begin
            tick();
            require(test_valid === 1'b1,
                    "unaccepted refresh valid remains asserted under backpressure");
        end
        test_ready = 1'b1;
        tick();
        require(test_request_count === 2,
                "the next queued request handshakes once after completion");

        @(negedge clk);
        reset_n = 1'b0;
        initialization_done = 1'b0;
        test_init_done = 1'b0;
        #1;
        require(periodic_valid === 1'b0 && periodic_pending_count === '0 &&
                !periodic_refresh.request_inflight,
                "reset clears periodic requests and pending counts");
        require(test_valid === 1'b0 && test_pending_count === '0 &&
                !backpressure_refresh.request_inflight,
                "reset cancels a stalled test request cleanly");

        $display("PASS: Phase 6 refresh integration tests completed: %0d checks, %0d requests, %0d AUTO REFRESH, %0d completion pulses",
                 check_count, request_accept_count, auto_refresh_count,
                 service_done_count);
        $finish;
    end

    initial begin
        #2_000_000;
        $display("FAIL: Phase 6 refresh integration testbench timeout at %0t", $time);
        $fatal(1, "PHASE6_REFRESH_TESTBENCH_TIMEOUT");
    end
endmodule
