`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

module tb_phase7_1_5_top_integration;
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
    tri [15:0] sdram_dq;
    logic sdram_model_drive = 1'b0;
    logic [15:0] sdram_model_dq = '0;
    logic dp_desc_valid;
    logic dp_desc_ready;
    logic dp_desc_write;
    logic [63:0] dp_desc_write_data;
    logic [7:0] dp_desc_write_strobe;
    logic [1:0] dp_desc_bank;
    logic [8:0] dp_desc_column;
    logic dp_busy;
    logic dp_cancel;
    logic dp_column_fire;
    logic dp_command_match;
    logic dp_command_mismatch;
    logic dp_cancel_rejected;
    logic dp_protocol_error;
    logic dp_start_valid;
    logic dp_start_ready = 1'b0;
    logic dp_is_write;
    logic [63:0] dp_write_data;
    logic [7:0] dp_write_strobe;
    logic [1:0] dp_bank;
    logic [8:0] dp_column;
    logic dp_done;
    logic [63:0] dp_read_data;
    logic dp_error;
    logic dp_write_burst_complete;
    logic [31:0] refresh_pending_request_count;
    logic refresh_request_overflow;
    logic [3:0] scheduler_state;
    logic timing_violation;
    timing_violation_t violation_code;
    logic [1:0] violation_bank;
    integer checks = 0;
    integer column_fire_count = 0;

    localparam logic [23:0] READ_ADDRESS = {2'b00, 13'h0011, 9'h004};
    localparam logic [23:0] WRITE_ADDRESS = {2'b01, 13'h0022, 9'h008};
    localparam logic [63:0] WRITE_DATA = 64'hA55A_0123_4567_89AB;

    always #5 clk = ~clk;
    assign sdram_dq = sdram_model_drive
        ? sdram_model_dq
        : {SDRAM_DATA_WIDTH{1'bz}};

    sdram_controller_top dut (
        .clk(clk), .reset_n(reset_n), .init_start(init_start),
        .host_request(host_request), .host_response(host_response),
        .host_timing_approved(host_timing_approved),
        .refresh_timing_approved(refresh_timing_approved),
        .maintenance_timing_approved(maintenance_timing_approved),
        .cke(cke), .init_busy(init_busy), .initialization_done(initialization_done),
        .cmd_valid(cmd_valid), .cmd_ready(cmd_ready),
        .cmd_command(cmd_command), .cmd_bank(cmd_bank), .cmd_address(cmd_address),
        .command_issued(command_issued),
        .sdram_clk(sdram_clk), .sdram_cs_n(sdram_cs_n),
        .sdram_ras_n(sdram_ras_n), .sdram_cas_n(sdram_cas_n),
        .sdram_we_n(sdram_we_n), .sdram_ba(sdram_ba), .sdram_a(sdram_a),
        .datapath_dqm(datapath_dqm), .sdram_dqm(sdram_dqm),
        .sdram_dq(sdram_dq),
        .dp_desc_valid(dp_desc_valid), .dp_desc_ready(dp_desc_ready),
        .dp_desc_write(dp_desc_write), .dp_desc_write_data(dp_desc_write_data),
        .dp_desc_write_strobe(dp_desc_write_strobe),
        .dp_desc_bank(dp_desc_bank), .dp_desc_column(dp_desc_column),
        .dp_busy(dp_busy), .dp_cancel(dp_cancel),
        .dp_column_fire(dp_column_fire), .dp_command_match(dp_command_match),
        .dp_command_mismatch(dp_command_mismatch),
        .dp_cancel_rejected(dp_cancel_rejected),
        .dp_protocol_error(dp_protocol_error),
        .dp_start_valid(dp_start_valid), .dp_start_ready(dp_start_ready),
        .dp_is_write(dp_is_write), .dp_write_data(dp_write_data),
        .dp_write_strobe(dp_write_strobe), .dp_bank(dp_bank),
        .dp_column(dp_column), .dp_done(dp_done),
        .dp_read_data(dp_read_data), .dp_error(dp_error),
        .dp_write_burst_complete(dp_write_burst_complete),
        .refresh_pending_request_count(refresh_pending_request_count),
        .refresh_request_overflow(refresh_request_overflow),
        .scheduler_state(scheduler_state), .timing_violation(timing_violation),
        .violation_code(violation_code), .violation_bank(violation_bank)
    );

    always @(posedge clk) begin
        if (reset_n && dp_column_fire)
            column_fire_count = column_fire_count + 1;
    end

    task automatic check(input logic condition, input string message);
        begin
            checks = checks + 1;
            if (!condition) begin
                $display("FAIL: %s", message);
                $fatal(1);
            end
        end
    endtask

    task automatic wait_state(input logic [3:0] expected, input integer timeout);
        begin
            integer elapsed;
            elapsed = 0;
            while (scheduler_state !== expected && elapsed < timeout) begin
                elapsed = elapsed + 1;
                @(posedge clk);
            end
            if (scheduler_state !== expected) begin
                $display("FAIL: timeout waiting for scheduler state %0d", expected);
                $fatal(1);
            end
        end
    endtask

    task automatic accept_host(input logic read_write, input logic [23:0] address,
                               input logic [63:0] data, input logic [7:0] strobe);
        begin
            @(negedge clk);
            host_request.request_valid = 1'b1;
            host_request.read_not_write = read_write;
            host_request.address = address;
            host_request.write_data = data;
            host_request.write_strobe = strobe;
            host_request.response_ready = 1'b0;
            wait (host_response.request_ready === 1'b1);
            @(posedge clk);
            #1;
            @(negedge clk);
            host_request.request_valid = 1'b0;
        end
    endtask

    task automatic accept_column(input sdram_command_t expected);
        begin
            wait (dp_desc_valid === 1'b1);
            dp_start_ready = 1'b1;
            @(posedge clk);
            #1;
            check(dp_busy && !dp_desc_ready,
                  "descriptor slot accepts and becomes busy");
            @(negedge clk);
            dp_start_ready = 1'b0;
            wait (cmd_valid === 1'b1 && cmd_command === expected);
            @(posedge clk);
            #1;
            check(column_fire_count >= 1,
                  "accepted matching column command generates dp_column_fire");
        end
    endtask

    initial begin
        host_request = '0;
        repeat (3) @(posedge clk);
        check(!initialization_done && !host_response.request_ready,
              "reset blocks initialization and host admission");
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
              "host admission opens after initialization");

        accept_host(1'b1, READ_ADDRESS, '0, 8'h00);
        wait_state(4'd2, 20);
        accept_column(COMMAND_READ);
        check(dp_busy && !dp_cancel && !dp_done,
              "READ operation remains active while CL2 data arrives");
        sdram_model_drive = 1'b1;
        sdram_model_dq = 16'hCDEF;
        @(posedge clk);
        #1;
        check(!dp_done && dp_read_data == '0,
              "READ does not capture before the CL2 beat-0 edge");
        @(negedge clk);
        sdram_model_dq = 16'hCDEF;
        @(posedge clk);
        #1;
        check(dp_read_data == 64'h0000_0000_0000_CDEF,
              "READ beat 0 is captured at CL2 in the low lane");
        @(negedge clk);
        sdram_model_dq = 16'h89AB;
        @(posedge clk);
        #1;
        check(dp_read_data == 64'h0000_0000_89AB_CDEF,
              "READ beat 1 is captured in order");
        @(negedge clk);
        sdram_model_dq = 16'h4567;
        @(posedge clk);
        #1;
        check(dp_read_data == 64'h0000_4567_89AB_CDEF,
              "READ beat 2 is captured in order");
        @(negedge clk);
        sdram_model_dq = 16'h0123;
        @(posedge clk);
        #1;
        check(dp_done && dp_read_data == 64'h0123_4567_89AB_CDEF,
              "READ completion follows capture of beat 3");
        sdram_model_drive = 1'b0;
        @(posedge clk);
        #1;
        check(host_response.response_valid &&
              host_response.read_data == 64'h0123_4567_89AB_CDEF &&
              !host_response.error_status,
              "physical READ completion stores exactly one response");

        repeat (3) begin
            @(posedge clk);
            #1;
            check(host_response.response_valid &&
                  host_response.read_data == 64'h0123_4567_89AB_CDEF,
                  "READ response remains stable under host backpressure");
        end
        @(negedge clk);
        host_request.response_ready = 1'b1;
        @(posedge clk);
        #1;
        check(!host_response.response_valid,
              "response slot clears exactly on host consumption");
        @(negedge clk);
        host_request.response_ready = 1'b0;

        accept_host(1'b0, WRITE_ADDRESS, WRITE_DATA, 8'hD7);
        wait_state(4'd2, 20);
        accept_column(COMMAND_WRITE);
        check(dp_busy && dp_desc_write && dp_desc_write_data == WRITE_DATA &&
              dp_desc_write_strobe == 8'hD7,
              "WRITE descriptor payload and strobe are integrated at the top");
        check(sdram_dq === WRITE_DATA[31:16],
              "WRITE starts with beat 0 sampled on the accepted command edge");
        check(datapath_dqm == 2'b10,
              "WRITE beat 1 presents its inverted byte-enable mask");
        @(posedge clk);
        #1;
        check(sdram_dq === WRITE_DATA[47:32],
              "WRITE beat 2 follows beat 1");
        check(datapath_dqm == 2'b10,
              "WRITE beat 2 presents its inverted byte-enable mask");
        @(posedge clk);
        #1;
        check(sdram_dq === WRITE_DATA[63:48] && datapath_dqm == 2'b00,
              "WRITE beat 3 advances with its byte mask");
        check(dp_write_burst_complete && dp_bank == 2'b01 &&
              dut.dp_write_burst_bank == dp_bank,
              "WRITE burst event uses the datapath descriptor bank");
        @(posedge clk);
        #1;
        check(dp_done && sdram_dq === WRITE_DATA[63:48],
              "WRITE done follows the final beat and holds DQ");
        check(!dp_write_burst_complete,
              "WRITE burst accounting event is a single pulse");
        @(posedge clk);
        #1;
        check(host_response.response_valid && !host_response.error_status,
              "physical WRITE completion produces one successful response");

        repeat (2) begin
            @(posedge clk);
            #1;
            check(host_response.response_valid && !host_response.error_status,
                  "successful WRITE response remains stable while stalled");
        end
        @(negedge clk);
        host_request.response_ready = 1'b1;
        @(posedge clk);
        #1;
        check(!host_response.response_valid,
              "WRITE error response is consumed exactly once");

        @(negedge clk);
        host_request.response_ready = 1'b0;
        force dut.dp_done = 1'b1;
        @(posedge clk);
        #1;
        check(dp_protocol_error,
              "illegal dp_done after no live transfer is flagged");
        @(negedge clk);
        release dut.dp_done;

        check(sdram_dq === 'z,
              "idle datapath releases the physical DQ bus");

        $display("PASS: Phase 7.1.5 top integration regression completed: %0d checks",
                 checks);
        $finish;
    end

    initial begin
        #200000;
        $display("FAIL: Phase 7.1.5 top integration timeout");
        $fatal(1);
    end

    initial begin
        $dumpfile("sim/waveforms/phase7_1_5_top.vcd");
        $dumpvars(0, tb_phase7_1_5_top_integration);
    end
endmodule
