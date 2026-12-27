`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

module tb_phase7_4_host_response;

    logic clk = 1'b0;
    logic reset_n = 1'b0;
    host_request_t host_request = '0;
    host_response_t host_response;

    logic refresh_req_valid = 1'b0;
    logic refresh_req_ready;
    logic refresh_service_done;
    logic cmd_valid;
    logic cmd_ready = 1'b1;
    sdram_command_t cmd_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] cmd_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] cmd_address;
    logic dp_desc_valid;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_desc_bank;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] dp_desc_column;
    logic dp_column_fire;
    logic dp_command_match;
    logic dp_command_mismatch;
    logic dp_protocol_error;
    logic dp_done = 1'b0;
    logic [HOST_READ_DATA_WIDTH-1:0] dp_read_data = '0;
    logic dp_error = 1'b0;
    logic dp_write_burst_complete = 1'b0;
    logic [3:0] scheduler_state;
    logic timing_violation;
    timing_violation_t violation_code;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] violation_bank;

    integer checks = 0;
    integer accepted_count = 0;
    integer response_count = 0;
    integer active_command_count = 0;
    integer column_command_count = 0;
    integer refresh_command_count = 0;
    integer completed_write_event_count = 0;
    logic [31:0] random_state = 32'h6D2B_79F5;

    localparam logic [HOST_ADDRESS_WIDTH-1:0] ALIGNED_ADDRESS = 24'h000000;

    always #5 clk = ~clk;

    sdram_command_scheduler dut (
        .clk(clk),
        .reset_n(reset_n),
        .host_request(host_request),
        .host_response(host_response),
        .initialization_done(1'b1),
        .init_cmd_valid(1'b0),
        .init_command(4'b0111),
        .init_bank(2'b00),
        .init_address(13'd0),
        .init_cmd_ready(),
        .host_timing_approved(1'b1),
        .refresh_timing_approved(1'b1),
        .maintenance_timing_approved(1'b1),
        .refresh_req_valid(refresh_req_valid),
        .refresh_req_ready(refresh_req_ready),
        .refresh_service_done(refresh_service_done),
        .cmd_valid(cmd_valid),
        .cmd_ready(cmd_ready),
        .cmd_command(cmd_command),
        .cmd_bank(cmd_bank),
        .cmd_address(cmd_address),
        .dp_desc_valid(dp_desc_valid),
        .dp_desc_ready(1'b1),
        .dp_desc_write(),
        .dp_desc_write_data(),
        .dp_desc_write_strobe(),
        .dp_desc_bank(dp_desc_bank),
        .dp_desc_column(dp_desc_column),
        .dp_busy(1'b0),
        .dp_cancel(),
        .dp_column_fire(dp_column_fire),
        .dp_command_match(dp_command_match),
        .dp_command_mismatch(dp_command_mismatch),
        .dp_cancel_rejected(),
        .dp_protocol_error(dp_protocol_error),
        .dp_start_valid(),
        .dp_start_ready(1'b0),
        .dp_is_write(),
        .dp_write_data(),
        .dp_write_strobe(),
        .dp_bank(),
        .dp_column(),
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
        if (reset_n) begin
            if (host_request.request_valid && host_response.request_ready)
                accepted_count = accepted_count + 1;
            if (host_response.response_valid && host_request.response_ready)
                response_count = response_count + 1;
            if (cmd_valid && cmd_ready) begin
                if (cmd_command == COMMAND_ACTIVE)
                    active_command_count = active_command_count + 1;
                if (cmd_command == COMMAND_READ ||
                    cmd_command == COMMAND_WRITE)
                    column_command_count = column_command_count + 1;
                if (cmd_command == COMMAND_AUTO_REFRESH)
                    refresh_command_count = refresh_command_count + 1;
            end
            if (dp_write_burst_complete)
                completed_write_event_count =
                    completed_write_event_count + 1;
        end
    end

    task automatic check(input logic condition, input string message);
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                $display("FAIL [Phase 7.4 check %0d at %0t]: %s",
                         checks, $time, message);
                $fatal(1);
            end
        end
    endtask

    function automatic logic [31:0] next_random(input logic [31:0] value);
        logic [31:0] next_value;
        begin
            next_value = value;
            next_value = next_value ^ (next_value << 13);
            next_value = next_value ^ (next_value >> 17);
            next_value = next_value ^ (next_value << 5);
            next_random = next_value;
        end
    endfunction

    task automatic submit_request(
        input logic read_not_write,
        input logic [HOST_ADDRESS_WIDTH-1:0] address,
        input logic [HOST_WRITE_DATA_WIDTH-1:0] write_data,
        input logic [HOST_WRITE_STROBE_WIDTH-1:0] write_strobe
    );
        integer elapsed;
        begin
            @(negedge clk);
            host_request.request_valid = 1'b1;
            host_request.read_not_write = read_not_write;
            host_request.address = address;
            host_request.write_data = write_data;
            host_request.write_strobe = write_strobe;
            elapsed = 0;
            while (host_response.request_ready !== 1'b1 &&
                   elapsed < 200) begin
                @(negedge clk);
                elapsed = elapsed + 1;
            end
            check(host_response.request_ready === 1'b1,
                  "host request becomes admissible within the bounded test window");
            @(posedge clk);
            #1;
            @(negedge clk);
            host_request.request_valid = 1'b0;
        end
    endtask

    task automatic wait_for_column_fire;
        integer elapsed;
        begin
            elapsed = 0;
            while (dp_column_fire !== 1'b1 && elapsed < 200) begin
                @(negedge clk);
                elapsed = elapsed + 1;
            end
            check(dp_column_fire === 1'b1,
                  "aligned host operation reaches a matching accepted column command");
            check(dp_command_match === 1'b1 && !dp_command_mismatch,
                  "accepted READ/WRITE command matches the stored descriptor");
            @(posedge clk);
            #1;
        end
    endtask

    task automatic complete_operation(
        input logic is_write,
        input logic [HOST_READ_DATA_WIDTH-1:0] result_data,
        input logic result_error
    );
        begin
            if (is_write) begin
                repeat (2) @(posedge clk);
                @(negedge clk);
                dp_write_burst_complete = 1'b1;
                @(posedge clk);
                #1;
                @(negedge clk);
                dp_write_burst_complete = 1'b0;
            end
            @(negedge clk);
            dp_read_data = result_data;
            dp_error = result_error;
            dp_done = 1'b1;
            @(posedge clk);
            #1;
            check(host_response.response_valid === 1'b1,
                  "one guarded datapath completion creates a host response");
            @(negedge clk);
            dp_done = 1'b0;
            dp_error = 1'b0;
        end
    endtask

    task automatic check_response(
        input logic [HOST_READ_DATA_WIDTH-1:0] expected_data,
        input logic expected_error
    );
        integer elapsed;
        begin
            elapsed = 0;
            while (host_response.response_valid !== 1'b1 &&
                   elapsed < 200) begin
                @(negedge clk);
                elapsed = elapsed + 1;
            end
            check(host_response.response_valid === 1'b1,
                  "response valid is asserted for the completed request");
            check(host_response.read_data === expected_data,
                  "response data matches the contract and operation result");
            check(host_response.error_status === expected_error,
                  "response error status matches the operation result");
        end
    endtask

    task automatic hold_response(
        input logic [HOST_READ_DATA_WIDTH-1:0] expected_data,
        input logic expected_error,
        input integer stall_cycles
    );
        integer cycle;
        begin
            host_request.response_ready = 1'b0;
            for (cycle = 0; cycle < stall_cycles; cycle = cycle + 1) begin
                @(posedge clk);
                #1;
                check(host_response.response_valid === 1'b1 &&
                      host_response.read_data === expected_data &&
                      host_response.error_status === expected_error,
                      "response valid and payload remain stable under backpressure");
            end
        end
    endtask

    task automatic consume_response;
        begin
            @(negedge clk);
            host_request.response_ready = 1'b1;
            @(posedge clk);
            #1;
            check(host_response.response_valid === 1'b0,
                  "response valid clears only after the response handshake");
            @(negedge clk);
            host_request.response_ready = 1'b0;
            repeat (2) begin
                @(posedge clk);
                #1;
                check(host_response.response_valid === 1'b0,
                      "consumed response is not emitted a second time");
            end
        end
    endtask

    task automatic run_refresh_while_response_stalled(
        input logic [HOST_READ_DATA_WIDTH-1:0] expected_data,
        input logic expected_error
    );
        integer elapsed;
        integer refresh_before;
        begin
            refresh_before = refresh_command_count;
            @(negedge clk);
            refresh_req_valid = 1'b1;
            check(refresh_req_ready === 1'b1,
                  "refresh request can be accepted while a host response is stalled");
            @(posedge clk);
            #1;
            @(negedge clk);
            refresh_req_valid = 1'b0;

            elapsed = 0;
            while (refresh_service_done !== 1'b1 && elapsed < 200) begin
                @(posedge clk);
                #1;
                elapsed = elapsed + 1;
                check(host_response.response_valid === 1'b1 &&
                      host_response.read_data === expected_data &&
                      host_response.error_status === expected_error,
                      "refresh/maintenance preserves the stalled response fields");
            end
            check(refresh_service_done === 1'b1,
                  "refresh maintenance completes while the response is pending");
            check(refresh_command_count == refresh_before + 1,
                  "exactly one AUTO REFRESH command services the request");
        end
    endtask

    integer before_accepted;
    integer before_active;
    integer before_columns;
    integer elapsed;
    integer random_index;
    integer random_stall;
    logic [31:0] random_word;
    logic [HOST_READ_DATA_WIDTH-1:0] random_data;
    logic [HOST_WRITE_STROBE_WIDTH-1:0] random_strobe;
    logic random_read;

    initial begin
        host_request = '0;
        repeat (2) @(posedge clk);
        @(negedge clk);
        reset_n = 1'b1;
        repeat (2) @(posedge clk);
        #1;

        check(host_response.request_ready === 1'b1,
              "host admission opens after initialization is reported complete");
        host_request.response_ready = 1'b1;
        repeat (2) begin
            @(posedge clk);
            #1;
            check(!host_response.response_valid,
                  "response_ready without response_valid creates no transfer");
        end
        host_request.response_ready = 1'b0;

        @(negedge clk);
        dp_done = 1'b1;
        @(posedge clk);
        #1;
        check(dp_protocol_error === 1'b1,
              "illegal completion is reported by the completion guard");
        check(!host_response.response_valid,
              "illegal completion without a host operation creates no response");
        @(negedge clk);
        dp_done = 1'b0;
        @(posedge clk);
        #1;

        submit_request(1'b1, ALIGNED_ADDRESS, '0, '0);
        wait_for_column_fire();
        complete_operation(1'b0, 64'hDEF0_9ABC_5678_1234, 1'b0);
        check_response(64'hDEF0_9ABC_5678_1234, 1'b0);
        hold_response(64'hDEF0_9ABC_5678_1234, 1'b0, 3);

        before_accepted = accepted_count;
        @(negedge clk);
        host_request.request_valid = 1'b1;
        host_request.read_not_write = 1'b0;
        host_request.address = ALIGNED_ADDRESS;
        host_request.write_data = 64'h0123_4567_89AB_CDEF;
        host_request.write_strobe = 8'hA5;
        repeat (2) begin
            @(posedge clk);
            #1;
            check(!host_response.request_ready &&
                  accepted_count == before_accepted,
                  "occupied response slot blocks a second host request");
            check(host_response.response_valid &&
                  host_response.read_data == 64'hDEF0_9ABC_5678_1234,
                  "blocked request cannot overwrite the pending READ response");
        end
        host_request.response_ready = 1'b1;
        @(posedge clk);
        check(!host_response.request_ready,
              "response pop and new request are not accepted on the same edge");
        #1;
        check(!host_response.response_valid &&
              host_response.request_ready === 1'b1,
              "request admission reopens after response consumption");
        @(posedge clk);
        #1;
        check(accepted_count == before_accepted + 1,
              "held request is accepted on the edge after response consumption");
        @(negedge clk);
        host_request.request_valid = 1'b0;
        host_request.response_ready = 1'b0;

        wait_for_column_fire();
        complete_operation(1'b1, 64'hDEF0_9ABC_5678_1234, 1'b0);
        check_response('0, 1'b0);
        check(completed_write_event_count == 1,
              "WRITE timing accounting event still occurs for the completed burst");
        hold_response('0, 1'b0, 2);
        run_refresh_while_response_stalled('0, 1'b0);
        consume_response();

        submit_request(1'b1, ALIGNED_ADDRESS, '0, '0);
        wait_for_column_fire();
        complete_operation(1'b0, 64'hCAFE_BABE_1357_9BDF, 1'b1);
        check_response('0, 1'b1);
        hold_response('0, 1'b1, 3);

        @(negedge clk);
        dp_done = 1'b1;
        @(posedge clk);
        #1;
        check(dp_protocol_error === 1'b1,
              "duplicate completion is reported by the completion guard");
        check(host_response.response_valid &&
              host_response.read_data == '0 &&
              host_response.error_status,
              "duplicate completion cannot alter a pending error response");
        @(negedge clk);
        dp_done = 1'b0;
        consume_response();

        before_active = active_command_count;
        before_columns = column_command_count;
        submit_request(1'b1, ALIGNED_ADDRESS | 24'h000001, '0, '0);
        check_response('0, 1'b1);
        check(active_command_count == before_active &&
              column_command_count == before_columns,
              "unaligned READ produces an error without ACTIVE/READ/WRITE commands");
        hold_response('0, 1'b1, 2);
        consume_response();

        before_active = active_command_count;
        before_columns = column_command_count;
        submit_request(1'b0, ALIGNED_ADDRESS | 24'h000003,
                       64'hCAFE_BABE_1357_9BDF, 8'hFF);
        check_response('0, 1'b1);
        check(active_command_count == before_active &&
              column_command_count == before_columns,
              "unaligned WRITE produces an error without ACTIVE/READ/WRITE commands");
        hold_response('0, 1'b1, 2);
        run_refresh_while_response_stalled('0, 1'b1);
        consume_response();

        for (random_index = 0; random_index < 16;
             random_index = random_index + 1) begin
            random_state = next_random(random_state);
            random_word = random_state;
            random_state = next_random(random_state);
            random_data = {random_state, random_word};
            random_state = next_random(random_state);
            random_strobe = random_state[7:0];
            random_read = random_state[8];
            random_state = next_random(random_state);
            random_stall = random_state[2:0];
            if (random_stall > 5)
                random_stall = random_stall - 3;

            repeat (random_state[1:0]) @(posedge clk);
            submit_request(random_read, ALIGNED_ADDRESS,
                           random_data, random_strobe);
            wait_for_column_fire();
            complete_operation(!random_read, random_data, 1'b0);
            if (random_read)
                check_response(random_data, 1'b0);
            else
                check_response('0, 1'b0);
            if (random_read)
                hold_response(random_data, 1'b0, random_stall);
            else
                hold_response('0, 1'b0, random_stall);
            consume_response();
        end

        check(accepted_count == response_count,
              "scoreboard observes exactly one consumed response per accepted request");
        check(column_command_count == 3 + 16,
              "only the three aligned directed transfers and randomized transfers issue column commands");
        check(active_command_count >= 1,
              "aligned host transfers issue required ACTIVE commands");
        check(refresh_command_count == 2,
              "both directed refresh requests are serviced exactly once");
        check(!dp_protocol_error && !timing_violation,
              "legal response testing leaves no protocol/timing error asserted");

        @(negedge clk);
        reset_n = 1'b0;
        host_request = '0;
        repeat (2) @(posedge clk);
        #1;
        check(host_response.response_valid === 1'b0 &&
              host_response.read_data === '0 &&
              host_response.error_status === 1'b0,
              "quiescent reset clears response valid, data, and error state");

        $display("PASS: Phase 7.4 host response tests completed: %0d checks",
                 checks);
        $finish;
    end

    initial begin
        #500000;
        $display("FAIL: Phase 7.4 host response test timeout");
        $fatal(1);
    end

    initial begin
        $dumpfile("sim/waveforms/phase7_4_host_response.vcd");
        $dumpvars(0, tb_phase7_4_host_response);
    end

endmodule
