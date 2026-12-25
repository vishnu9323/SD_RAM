`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

module tb_phase6_6_integration;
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
    logic command_issued;

    logic sdram_clk;
    logic sdram_cs_n;
    logic sdram_ras_n;
    logic sdram_cas_n;
    logic sdram_we_n;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] sdram_ba;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] sdram_a;
    logic [1:0] datapath_dqm;
    logic [1:0] sdram_dqm;
    tri [SDRAM_DATA_WIDTH-1:0] sdram_dq;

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
    integer accepted_command_count = 0;
    integer accepted_auto_refresh_count = 0;
    integer refresh_service_done_count = 0;
    integer saved_command_count;
    logic previous_host_approval;
    logic previous_refresh_approval;
    logic previous_maintenance_approval;
    logic previous_timing_allowed;
    logic selected_host_approval;
    logic selected_refresh_approval;
    logic selected_maintenance_approval;
    logic selected_phase5_approval;

    localparam logic [3:0] SCH_REFRESH_PRE_QUERY  = 4'd9;
    localparam logic [3:0] SCH_REFRESH_BANK_SCAN  = 4'd10;
    localparam logic [3:0] SCH_REFRESH_AUTO_QUERY = 4'd12;
    localparam logic [3:0] SCH_TRAS_PRE_QUERY     = 4'd14;

    always #5 clk = ~clk;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            dp_busy <= 1'b0;
        else if (dp_done)
            dp_busy <= 1'b0;
        else if (dp_start_valid && dp_start_ready)
            dp_busy <= 1'b1;
    end

    sdram_controller_top #(
        .INIT_POWERUP_DELAY_CYCLES(8)
    ) dut (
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
        .command_issued(command_issued),
        .sdram_clk(sdram_clk),
        .sdram_cs_n(sdram_cs_n),
        .sdram_ras_n(sdram_ras_n),
        .sdram_cas_n(sdram_cas_n),
        .sdram_we_n(sdram_we_n),
        .sdram_ba(sdram_ba),
        .sdram_a(sdram_a),
        .datapath_dqm(datapath_dqm),
        .sdram_dqm(sdram_dqm),
        .sdram_dq(sdram_dq),
        .dp_start_valid(dp_start_valid),
        .dp_start_ready(dp_start_ready),
        .dp_desc_ready(dp_start_ready),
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
        if (!reset_n) begin
            previous_host_approval <= 1'b0;
            previous_refresh_approval <= 1'b0;
            previous_maintenance_approval <= 1'b0;
            previous_timing_allowed <= 1'b0;
            selected_host_approval <= 1'b0;
            selected_refresh_approval <= 1'b0;
            selected_maintenance_approval <= 1'b0;
            selected_phase5_approval <= 1'b0;
        end else begin
            if (initialization_done &&
                dut.command_scheduler.timing_command_allowed) begin
                case (scheduler_state)
                    4'd3, 4'd4, 4'd5: begin
                        if (host_timing_approved) begin
                            selected_host_approval <= 1'b1;
                            selected_phase5_approval <= 1'b1;
                        end
                    end
                    4'd9, 4'd10, 4'd14: begin
                        if (maintenance_timing_approved) begin
                            selected_maintenance_approval <= 1'b1;
                            selected_phase5_approval <= 1'b1;
                        end
                    end
                    4'd12: begin
                        if (refresh_timing_approved) begin
                            selected_refresh_approval <= 1'b1;
                            selected_phase5_approval <= 1'b1;
                        end
                    end
                    default: begin
                    end
                endcase
            end
            if (initialization_done && command_issued) begin
                case (cmd_command)
                    COMMAND_ACTIVE, COMMAND_READ, COMMAND_WRITE:
                        check(selected_host_approval,
                              "host command issue must follow host-class approval at selection");
                    COMMAND_PRECHARGE:
                        check(selected_host_approval || selected_maintenance_approval,
                              "PRECHARGE issue must follow host or maintenance approval at selection");
                    COMMAND_AUTO_REFRESH:
                        check(selected_refresh_approval,
                              "AUTO REFRESH issue must follow refresh approval at selection");
                    default: begin
                    end
                endcase
                check(selected_phase5_approval,
                      "normal command issue must follow Phase 5 timing approval at selection");
                selected_host_approval <= 1'b0;
                selected_refresh_approval <= 1'b0;
                selected_maintenance_approval <= 1'b0;
                selected_phase5_approval <= 1'b0;
            end
            previous_host_approval <= host_timing_approved;
            previous_refresh_approval <= refresh_timing_approved;
            previous_maintenance_approval <= maintenance_timing_approved;
            previous_timing_allowed <= dut.command_scheduler.timing_command_allowed;
        end

        if (reset_n && command_issued) begin
            if ({sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_we_n} !== cmd_command) begin
                $display("FAIL: physical command pins do not match accepted command");
                $fatal(1);
            end
            if (sdram_ba !== cmd_bank || sdram_a !== cmd_address) begin
                $display("FAIL: physical bank/address do not match accepted command");
                $fatal(1);
            end
            accepted_command_count <= accepted_command_count + 1;
            if (cmd_command == COMMAND_AUTO_REFRESH)
                accepted_auto_refresh_count <= accepted_auto_refresh_count + 1;
        end
        if (reset_n && dut.refresh_service_done)
            refresh_service_done_count <= refresh_service_done_count + 1;
    end

    task automatic check(input logic condition, input string message);
        begin
            check_count = check_count + 1;
            if (!condition) begin
                $display("FAIL: %s scheduler_state=%0d cmd=%b", message,
                         scheduler_state, cmd_command);
                $fatal(1);
            end
        end
    endtask

    task automatic accept_command(input sdram_command_t expected_command);
        begin
            if ((expected_command == COMMAND_READ) ||
                (expected_command == COMMAND_WRITE)) begin
                wait (dp_start_valid === 1'b1);
                check(dp_is_write == (expected_command == COMMAND_WRITE),
                      "pre-armed descriptor direction matches the column command");
                dp_start_ready = 1'b1;
                @(posedge clk);
                #1;
                @(negedge clk);
                dp_start_ready = 1'b0;
            end
            wait (cmd_valid === 1'b1);
            #1;
            check(cmd_command == expected_command, "unexpected command at physical boundary");
            check(cmd_ready, "physical command stage should be ready when CKE is active");
            check(command_issued, "physical command issue must equal scheduler handshake");
            check({sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_we_n} == expected_command,
                  "physical control pins do not encode the scheduler command");
            saved_command_count = accepted_command_count;
            @(posedge clk);
            #1;
            check(accepted_command_count == saved_command_count + 1,
                  "one scheduler handshake must issue exactly one physical command");
        end
    endtask

    task automatic send_host(input logic read_not_write,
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
            check(host_timing_approved, "host class grant must be high on accepted request");
            @(posedge clk);
            #1;
            @(negedge clk);
            host_request.request_valid = 1'b0;
        end
    endtask

    task automatic accept_dp_start(input logic expected_write);
        begin
            check(dp_busy && !dp_start_valid,
                  "accepted column command consumes the pre-armed descriptor");
            check(dp_is_write == expected_write, "datapath operation direction mismatch");
            check(dp_bank == 2'b01 && dp_column == 9'h000,
                  "datapath address did not preserve accepted host request");
            if (expected_write) begin
                check(dp_write_data == 64'hA55A_0123_4567_89AB,
                      "write payload did not pass through top boundary");
                check(dp_write_strobe == 8'hFF,
                      "write strobe did not pass through top boundary");
            end
        end
    endtask

    task automatic finish_read(input integer delay_cycles,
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
            check(host_response.response_valid, "dp_done must produce a host response");
            check(host_response.read_data == value, "READ data must pass through completion");
            @(negedge clk);
            dp_done = 1'b0;
            wait (host_response.response_valid === 1'b0);
        end
    endtask

    task automatic finish_write;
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
            check(host_response.response_valid, "WRITE completion must produce a host response");
            @(negedge clk);
            dp_done = 1'b0;
            wait (host_response.response_valid === 1'b0);
        end
    endtask

    initial begin
        host_request = '0;
        host_request.response_ready = 1'b1;
        datapath_dqm = 2'b10;
        dp_start_ready = 1'b0;
        dp_done = 1'b0;
        dp_read_data = '0;
        dp_error = 1'b0;
        dp_write_burst_complete = 1'b0;
        previous_host_approval = 1'b0;
        previous_refresh_approval = 1'b0;
        previous_maintenance_approval = 1'b0;
        previous_timing_allowed = 1'b0;

        #1;
        check(!host_timing_approved && !refresh_timing_approved &&
              !maintenance_timing_approved,
              "all class grants must be low during reset and before initialization");
        check(!cmd_ready && !command_issued, "physical stage must not issue during reset");
        check(!cke && sdram_dqm == 2'b11, "reset must disable CKE and mask DQ outputs");
        check({sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_we_n} == 4'b1111,
              "reset must place command pins in inhibit state");
        check(sdram_dq === {SDRAM_DATA_WIDTH{1'bz}}, "command stage must not drive DQ");

        repeat (3) @(posedge clk);
        @(negedge clk);
        reset_n = 1'b1;
        repeat (3) begin
            @(posedge clk);
            #1;
            check(!host_response.request_ready && !host_timing_approved,
                  "host request must remain blocked before initialization");
        end
        @(negedge clk);
        init_start = 1'b1;
        @(posedge clk);
        @(negedge clk);
        init_start = 1'b0;

        accept_command(COMMAND_PRECHARGE);
        accept_command(COMMAND_AUTO_REFRESH);
        accept_command(COMMAND_AUTO_REFRESH);
        accept_command(COMMAND_LOAD_MODE);
        wait (initialization_done === 1'b1);
        #1;
        check(host_timing_approved && !refresh_timing_approved &&
              !maintenance_timing_approved,
              "ARBITRATE must grant only host class after initialization");
        check(sdram_dqm == datapath_dqm, "active DQM control must pass through top-level stage");
        check(accepted_auto_refresh_count == 2,
              "initialization refresh commands must reach the physical pins");

        send_host(1'b1, {2'b01, 13'h0012, 9'h000});
        accept_command(COMMAND_ACTIVE);
        accept_command(COMMAND_READ);
        accept_dp_start(1'b0);
        finish_read(3, 64'h1122_3344_5566_7788);

        // Cross the real refresh interval with a host datapath transaction in
        // progress. Refresh is accepted and remains pending, then wins arbiter
        // priority after the datapath completion and host response handshake.
        repeat (600) @(posedge clk);
        send_host(1'b1, {2'b01, 13'h0012, 9'h000});
        accept_command(COMMAND_READ);
        accept_dp_start(1'b0);
        repeat (250) @(posedge clk);
        check(accepted_auto_refresh_count == 2,
              "refresh must not interrupt an outstanding datapath operation");
        check(!host_response.request_ready,
              "new host request must not be accepted while datapath operation is active");
        finish_read(0, 64'h8877_6655_4433_2211);

        wait (scheduler_state == SCH_REFRESH_PRE_QUERY ||
              scheduler_state == SCH_REFRESH_BANK_SCAN);
        #1;
        check(maintenance_timing_approved && !host_timing_approved &&
              !refresh_timing_approved,
              "refresh PRECHARGE states must grant maintenance independently");
        wait (scheduler_state == SCH_REFRESH_AUTO_QUERY);
        #1;
        check(refresh_timing_approved && !host_timing_approved &&
              !maintenance_timing_approved,
              "AUTO REFRESH query must grant refresh class independently");
        wait (accepted_auto_refresh_count == 3);
        wait (refresh_service_done_count == 1);
        check(!refresh_request_overflow, "refresh overflow must remain clear in bounded scenario");

        send_host(1'b0, {2'b01, 13'h0012, 9'h000});
        accept_command(COMMAND_ACTIVE);
        accept_command(COMMAND_WRITE);
        accept_dp_start(1'b1);
        finish_write();

        wait (accepted_auto_refresh_count == 4);
        wait (refresh_service_done_count == 2);
        check(accepted_auto_refresh_count == 4,
              "exactly two periodic refreshes must issue after two initialization refreshes");
        check(refresh_service_done_count == 2,
              "refresh service completion must occur once per periodic AUTO REFRESH");
        check(!refresh_request_overflow, "no refresh backlog overflow expected in bounded scenario");
        check(accepted_command_count > accepted_auto_refresh_count,
              "host and maintenance commands must share physical issue path");

        $display("PASS: Phase 6.6 integrated top tests completed: %0d checks, %0d physical commands, %0d AUTO REFRESH",
                 check_count, accepted_command_count, accepted_auto_refresh_count);
        $finish;
    end

    initial begin
        #300000;
        $display("FAIL: Phase 6.6 integration timeout");
        $fatal(1);
    end

`ifndef NO_WAVE
    initial begin
        $dumpfile("sim/waveforms/phase6_6_integration.vcd");
        $dumpvars(0, tb_phase6_6_integration);
    end
`endif
endmodule
