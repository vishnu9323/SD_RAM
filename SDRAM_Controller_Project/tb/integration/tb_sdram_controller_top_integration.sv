`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

module tb_sdram_controller_top_integration;
    localparam logic [3:0] SCH_REFRESH_AUTO_QUERY = 4'd12;

    logic clk = 1'b0;
    logic reset_n = 1'b0;
    logic init_start = 1'b0;
    host_request_t host_request;
    host_response_t host_response;

    logic host_timing_approved;
    logic refresh_timing_approved;
    logic maintenance_timing_approved;

    logic cke;
    logic init_busy;
    logic initialization_done;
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

    logic [31:0] refresh_pending_request_count;
    logic refresh_request_overflow;
    logic [3:0] scheduler_state;
    logic timing_violation;
    timing_violation_t violation_code;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] violation_bank;

    integer check_count = 0;
    integer accepted_auto_refresh_count = 0;
    integer refresh_service_done_count = 0;

    always #5 clk = ~clk;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            dp_busy <= 1'b0;
        else if (dp_done)
            dp_busy <= 1'b0;
        else if (dp_start_valid && dp_start_ready)
            dp_busy <= 1'b1;
    end

    sdram_controller_top dut (
        .clk(clk),
        .reset_n(reset_n),
        .init_start(init_start),
        .host_request(host_request),
        .host_response(host_response),
        .host_timing_approved(host_timing_approved),
        .refresh_timing_approved(refresh_timing_approved),
        .maintenance_timing_approved(maintenance_timing_approved),
        .cke(cke),
        .init_busy(init_busy),
        .initialization_done(initialization_done),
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
        .refresh_pending_request_count(refresh_pending_request_count),
        .refresh_request_overflow(refresh_request_overflow),
        .scheduler_state(scheduler_state),
        .timing_violation(timing_violation),
        .violation_code(violation_code),
        .violation_bank(violation_bank)
    );

    always @(posedge clk) begin
        if (reset_n && cmd_valid && cmd_ready &&
            (cmd_command == COMMAND_AUTO_REFRESH))
            accepted_auto_refresh_count <= accepted_auto_refresh_count + 1;
        if (reset_n && dut.refresh_service_done)
            refresh_service_done_count <= refresh_service_done_count + 1;
    end

    task automatic check(input logic condition, input string message);
        begin
            check_count = check_count + 1;
            if (!condition) begin
                $display("FAIL: %s", message);
                $fatal(1);
            end
        end
    endtask

    task automatic accept_stalled_command(input sdram_command_t expected_command);
        logic [SDRAM_BANK_ADDR_WIDTH-1:0] saved_bank;
        logic [SDRAM_ADDR_PIN_WIDTH-1:0] saved_address;
        integer stall_cycle;
        begin
            if ((expected_command == COMMAND_READ) ||
                (expected_command == COMMAND_WRITE)) begin
                wait (dp_start_valid === 1'b1);
                dp_start_ready = 1'b1;
                @(posedge clk);
                #1;
                @(negedge clk);
                dp_start_ready = 1'b0;
            end
            wait (cmd_valid === 1'b1);
            check(cmd_command == expected_command, "unexpected command at top-level output");
            saved_bank = cmd_bank;
            saved_address = cmd_address;
            @(negedge clk);
            cmd_ready = 1'b0;
            for (stall_cycle = 0; stall_cycle < 2; stall_cycle = stall_cycle + 1) begin
                @(posedge clk);
                #1;
                check(cmd_valid, "command valid dropped during backpressure");
                check(cmd_command == expected_command, "command changed during backpressure");
                check(cmd_bank == saved_bank && cmd_address == saved_address,
                      "command address changed during backpressure");
            end
            @(negedge clk);
            cmd_ready = 1'b1;
            @(posedge clk);
            #1;
            @(negedge clk);
            cmd_ready = 1'b0;
        end
    endtask

    task automatic issue_host(input logic read_not_write,
                              input logic [HOST_ADDRESS_WIDTH-1:0] address);
        begin
            @(negedge clk);
            host_request.request_valid = 1'b1;
            host_request.read_not_write = read_not_write;
            host_request.address = address;
            host_request.write_data = 64'hA55A_0123_4567_89AB;
            host_request.write_strobe = 8'hFF;
            host_request.response_ready = 1'b1;
            wait (host_response.request_ready === 1'b1);
            @(posedge clk);
            #1;
            @(negedge clk);
            host_request.request_valid = 1'b0;
        end
    endtask

    task automatic accept_datapath_start(input logic expected_write);
        begin
            check(dp_busy && !dp_start_valid,
                  "accepted column command consumes the pre-armed descriptor");
            check(dp_is_write == expected_write, "datapath operation direction mismatch");
            check(dp_bank == 2'b01, "datapath bank did not match accepted host request");
            check(dp_column == 9'h000, "datapath column did not match accepted host request");
            if (expected_write) begin
                check(dp_write_data == 64'hA55A_0123_4567_89AB,
                      "write data was not passed through the top");
                check(dp_write_strobe == 8'hFF,
                      "write strobe was not passed through the top");
            end
        end
    endtask

    task automatic complete_read(input integer delay_cycles,
                                 input logic [HOST_READ_DATA_WIDTH-1:0] value);
        integer delay_index;
        begin
            for (delay_index = 0; delay_index < delay_cycles; delay_index = delay_index + 1)
                @(posedge clk);
            @(negedge clk);
            dp_read_data = value;
            dp_error = 1'b0;
            dp_done = 1'b1;
            @(posedge clk);
            #1;
            check(host_response.response_valid, "read completion did not produce host response");
            check(host_response.read_data == value, "read data did not reach host response");
            check(!host_response.error_status, "unexpected read error status");
            @(negedge clk);
            dp_done = 1'b0;
            wait (host_response.response_valid === 1'b0);
        end
    endtask

    task automatic complete_write;
        begin
            repeat (2) @(posedge clk);
            @(negedge clk);
            dp_write_burst_complete = 1'b1;
            @(posedge clk);
            @(negedge clk);
            dp_write_burst_complete = 1'b0;
            repeat (2) @(posedge clk);
            @(negedge clk);
            dp_done = 1'b1;
            @(posedge clk);
            #1;
            check(host_response.response_valid, "write completion did not produce host response");
            @(negedge clk);
            dp_done = 1'b0;
            wait (host_response.response_valid === 1'b0);
        end
    endtask

    initial begin
        host_request = '0;
        host_request.response_ready = 1'b1;
        host_timing_approved = 1'b1;
        refresh_timing_approved = 1'b1;
        maintenance_timing_approved = 1'b1;
        cmd_ready = 1'b0;
        dp_start_ready = 1'b0;
        dp_done = 1'b0;
        dp_read_data = '0;
        dp_error = 1'b0;
        dp_write_burst_complete = 1'b0;

        repeat (4) @(posedge clk);
        @(negedge clk);
        reset_n = 1'b1;
        init_start = 1'b1;
        @(posedge clk);
        @(negedge clk);
        init_start = 1'b0;

        accept_stalled_command(COMMAND_PRECHARGE);
        accept_stalled_command(COMMAND_AUTO_REFRESH);
        accept_stalled_command(COMMAND_AUTO_REFRESH);
        accept_stalled_command(COMMAND_LOAD_MODE);
        wait (initialization_done === 1'b1);
        check(cke, "CKE should be high after initialization");
        check(accepted_auto_refresh_count == 2,
              "initialization refreshes should be visible at the command boundary");

        // A held host request must remain unaccepted while its real approval is low.
        host_timing_approved = 1'b0;
        @(negedge clk);
        host_request.request_valid = 1'b1;
        host_request.read_not_write = 1'b1;
        host_request.address = {2'b01, 13'h0012, 9'h000};
        repeat (3) begin
            @(posedge clk);
            #1;
            check(!host_response.request_ready, "host request accepted with approval low");
        end
        @(negedge clk);
        host_timing_approved = 1'b1;
        wait (host_response.request_ready === 1'b1);
        @(posedge clk);
        #1;
        @(negedge clk);
        host_request.request_valid = 1'b0;

        accept_stalled_command(COMMAND_ACTIVE);
        accept_stalled_command(COMMAND_READ);
        cmd_ready = 1'b1;
        accept_datapath_start(1'b0);
        complete_read(3, 64'h1122_3344_5566_7788);

        // Hold an accepted operation across the real periodic interval. The
        // request can queue while DP_WAIT is active, but service waits for it.
        repeat (600) @(posedge clk);
        issue_host(1'b1, {2'b01, 13'h0012, 9'h000});
        accept_stalled_command(COMMAND_READ);
        cmd_ready = 1'b1;
        accept_datapath_start(1'b0);
        refresh_timing_approved = 1'b0;
        repeat (250) @(posedge clk);
        check(accepted_auto_refresh_count == 2,
              "refresh was issued before the outstanding datapath operation completed");
        complete_read(0, 64'h8877_6655_4433_2211);

        wait (scheduler_state == SCH_REFRESH_AUTO_QUERY);
        repeat (8) @(posedge clk);
        check(accepted_auto_refresh_count == 2,
              "AUTO REFRESH ignored a closed refresh approval gate");
        check(refresh_pending_request_count == 0,
              "refresh request should be held as one in-flight scheduler request");
        refresh_timing_approved = 1'b1;
        wait (accepted_auto_refresh_count == 3);
        wait (refresh_service_done_count == 1);
        check(!refresh_request_overflow, "refresh request counter overflowed during first service");

        issue_host(1'b0, {2'b01, 13'h0012, 9'h000});
        accept_stalled_command(COMMAND_ACTIVE);
        accept_stalled_command(COMMAND_WRITE);
        cmd_ready = 1'b1;
        accept_datapath_start(1'b1);
        complete_write();

        wait (accepted_auto_refresh_count == 4);
        wait (refresh_service_done_count == 2);
        check(!refresh_request_overflow, "refresh request counter overflowed during repeated service");
        check(accepted_auto_refresh_count == 4,
              "periodic refresh did not generate exactly one command per serviced interval");
        check(refresh_service_done_count == 2,
              "periodic refresh completion pulses were not exactly once per service");

        $display("PASS: Phase 6.5 top-level integration tests completed: %0d checks",
                 check_count);
        $finish;
    end

    initial begin
        #400000;
        $display("FAIL: Phase 6.5 top-level integration timeout");
        $fatal(1);
    end

    initial begin
        $dumpfile("sim/waveforms/phase6_5_top_level_integration.vcd");
        $dumpvars(0, tb_sdram_controller_top_integration);
    end
endmodule
