`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

module tb_phase7_0_architecture_audit;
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
    logic sdram_model_drive = 1'b0;
    logic [SDRAM_DATA_WIDTH-1:0] sdram_model_dq = '0;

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
    integer accepted_column_count = 0;
    integer write_event_count = 0;
    integer saved_command_count;

    localparam logic [3:0] SCH_DP_START = 4'd6;
    localparam logic [3:0] SCH_DP_WAIT = 4'd7;
    localparam logic [3:0] SCH_HOST_RESPONSE = 4'd8;
    localparam logic [HOST_ADDRESS_WIDTH-1:0] TEST_ADDRESS =
        {2'b00, 13'h0011, 9'h004};
    localparam logic [HOST_WRITE_DATA_WIDTH-1:0] TEST_WRITE_DATA =
        64'hA55A_0123_4567_89AB;

    always #5 clk = ~clk;
    assign sdram_dq = sdram_model_drive
        ? sdram_model_dq
        : {SDRAM_DATA_WIDTH{1'bz}};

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
        if (reset_n && command_issued) begin
            if ({sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_we_n} !== cmd_command ||
                sdram_ba !== cmd_bank || sdram_a !== cmd_address) begin
                $display("FAIL: physical command pins differ from accepted command");
                $fatal(1);
            end
            accepted_command_count <= accepted_command_count + 1;
            if ((cmd_command == COMMAND_READ) || (cmd_command == COMMAND_WRITE))
                accepted_column_count <= accepted_column_count + 1;
        end
    end

    always @(posedge clk) begin
        if (reset_n && dp_write_burst_complete)
            write_event_count <= write_event_count + 1;
    end

    task automatic check(input logic condition, input string message);
        begin
            check_count = check_count + 1;
            if (!condition) begin
                $display("FAIL: %s state=%0d cmd=%b", message, scheduler_state, cmd_command);
                $fatal(1);
            end
        end
    endtask

    task automatic accept_command(input sdram_command_t expected);
        begin
            if ((expected == COMMAND_READ) || (expected == COMMAND_WRITE)) begin
                wait (dp_start_valid === 1'b1);
                check(dp_is_write == (expected == COMMAND_WRITE),
                      "pre-armed descriptor direction matches the column command");
                dp_start_ready = 1'b1;
                @(posedge clk);
                #1;
                @(negedge clk);
                dp_start_ready = 1'b0;
            end
            wait (cmd_valid === 1'b1);
            #1;
            check(cmd_command == expected, "unexpected scheduler command");
            check(command_issued, "physical stage should accept while CKE is active");
            saved_command_count = accepted_command_count;
            @(posedge clk);
            #1;
            check(accepted_command_count == saved_command_count + 1,
                  "command acceptance must be exactly once");
        end
    endtask

    task automatic issue_host_request(input logic read_not_write);
        begin
            @(negedge clk);
            host_request.request_valid = 1'b1;
            host_request.read_not_write = read_not_write;
            host_request.address = TEST_ADDRESS;
            host_request.write_data = TEST_WRITE_DATA;
            host_request.write_strobe = 8'hD7;
            wait (host_response.request_ready === 1'b1);
            @(posedge clk);
            #1;
            @(negedge clk);
            host_request.request_valid = 1'b0;
        end
    endtask

    initial begin
        host_request = '0;
        host_request.response_ready = 1'b0;
        dp_start_ready = 1'b0;

        #1;
        check(!host_response.request_ready && !cke,
              "reset blocks host admission and keeps CKE low");
        check(sdram_dq === {SDRAM_DATA_WIDTH{1'bz}},
              "idle top releases the SDRAM DQ bus");
        repeat (3) @(posedge clk);
        @(negedge clk);
        reset_n = 1'b1;
        repeat (2) @(posedge clk);
        @(negedge clk);
        init_start = 1'b1;
        @(posedge clk);
        @(negedge clk);
        init_start = 1'b0;
        wait (initialization_done === 1'b1);
        #1;
        check(host_response.request_ready,
              "host request becomes admissible after initialization");

        issue_host_request(1'b1);
        accept_command(COMMAND_ACTIVE);
        begin : column_count_before_read
            integer before_columns;
            before_columns = accepted_column_count;
        accept_command(COMMAND_READ);
            check(accepted_column_count == before_columns + 1 && dp_busy &&
                  scheduler_state == SCH_DP_WAIT && !dp_is_write,
                  "accepted READ command fires the pre-armed descriptor exactly once");
        end
        sdram_model_drive = 1'b1;
        sdram_model_dq = 16'hCDEF;
        @(posedge clk);
        #1;
        check(dp_busy && !host_response.response_valid && dp_read_data == '0,
              "READ waits through the first CL2 cycle without capture");
        @(negedge clk);
        sdram_model_dq = 16'hCDEF;
        @(posedge clk);
        #1;
        check(dp_read_data == 64'h0000_0000_0000_CDEF,
              "READ beat 0 is captured at n+2");
        @(negedge clk);
        sdram_model_dq = 16'h89AB;
        @(posedge clk);
        #1;
        check(dp_read_data == 64'h0000_0000_89AB_CDEF,
              "READ beat 1 is assembled in the next lane");
        @(negedge clk);
        sdram_model_dq = 16'h4567;
        @(posedge clk);
        #1;
        check(dp_read_data == 64'h0000_4567_89AB_CDEF,
              "READ beat 2 is assembled in the next lane");
        @(negedge clk);
        sdram_model_dq = 16'h0123;
        @(posedge clk);
        #1;
        check(dp_done && dp_read_data == 64'h0123_4567_89AB_CDEF,
              "READ completion follows beat 3 at n+5");
        sdram_model_drive = 1'b0;
        @(posedge clk);
        #1;
        check(scheduler_state == 4'd0 && host_response.response_valid,
              "physical READ completion creates one host response");
        check(host_response.read_data == 64'h0123_4567_89AB_CDEF &&
              !host_response.error_status,
              "captured READ result reaches the host response");
        repeat (2) begin
            @(posedge clk);
            #1;
            check(host_response.response_valid &&
                  host_response.read_data == 64'h0123_4567_89AB_CDEF,
                  "response payload remains stable while host response_ready is low");
        end
        @(negedge clk);
        host_request.response_ready = 1'b1;
        @(posedge clk);
        #1;
        @(negedge clk);
        host_request.response_ready = 1'b0;
        check(!host_response.response_valid,
              "response_valid clears after the host response handshake");

        issue_host_request(1'b0);
        accept_command(COMMAND_WRITE);
        check(scheduler_state == SCH_DP_WAIT && dp_busy && dp_is_write,
              "accepted WRITE command fires its pre-armed descriptor");
        check(dp_write_data == TEST_WRITE_DATA && dp_write_strobe == 8'hD7,
              "host WRITE payload and byte strobe reach the physical datapath");
        check(dp_bank == 2'b00 && dp_column == 9'h004,
              "decoded WRITE bank and column are preserved");
        check(sdram_dq === TEST_WRITE_DATA[31:16],
              "WRITE beat 0 is sampled on the accepted command edge");
        @(posedge clk);
        #1;
        check(dp_busy && dp_write_data == TEST_WRITE_DATA &&
              sdram_dq === TEST_WRITE_DATA[47:32],
              "WRITE descriptor remains stable through beat 1");
        @(posedge clk);
        #1;
        check(sdram_dq === TEST_WRITE_DATA[63:48] &&
              dp_write_burst_complete && dp_bank == 2'b00 &&
              dut.dp_write_burst_bank == dp_bank,
              "WRITE beat 3 produces a bank-matched Phase 5 event");
        @(posedge clk);
        #1;
        check(dp_done && !dp_write_burst_complete &&
              sdram_dq === TEST_WRITE_DATA[63:48],
              "WRITE completion follows the final beat and holds DQ");
        @(posedge clk);
        #1;
        check(host_response.response_valid && !host_response.error_status,
              "physical WRITE completion produces a successful response");
        host_request.response_ready = 1'b1;
        @(posedge clk);
        #1;
        check(!host_response.response_valid,
              "WRITE response is consumed exactly once");

        check(write_event_count == 1,
              "exactly one WRITE accounting event was sampled");
        $display("PASS: Phase 7.0/7.2 datapath integration audit completed: %0d checks, %0d physical commands",
                 check_count, accepted_command_count);
        $finish;
    end

    initial begin
        #100000;
        $display("FAIL: Phase 7.0 audit timeout");
        $fatal(1);
    end

    initial begin
        $dumpfile("sim/waveforms/phase7_0_architecture_audit.vcd");
        $dumpvars(0, tb_phase7_0_architecture_audit);
    end
endmodule
