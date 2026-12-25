`timescale 1ns/1ps

import sdram_pkg::*;

module tb_sdram_approval_scheduler_smoke;
    logic clk = 1'b0;
    logic reset_n = 1'b0;
    host_request_t host_request;
    host_response_t host_response;
    logic host_timing_approved;
    logic refresh_timing_approved;
    logic maintenance_timing_approved;
    logic [3:0] scheduler_state;
    logic cmd_valid;
    logic cmd_ready;
    sdram_command_t cmd_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] cmd_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] cmd_address;
    logic dp_start_valid;
    logic dp_done;
    logic cmd_accepted;
    logic sdram_cke;
    logic sdram_cs_n;
    logic sdram_ras_n;
    logic sdram_cas_n;
    logic sdram_we_n;
    logic [1:0] sdram_ba;
    logic [12:0] sdram_a;
    logic [1:0] sdram_dqm;
    integer commands = 0;

    always #5 clk = ~clk;

    sdram_command_approval_policy policy (
        .reset_n(reset_n), .initialization_done(reset_n),
        .scheduler_state(scheduler_state),
        .host_timing_approved(host_timing_approved),
        .refresh_timing_approved(refresh_timing_approved),
        .maintenance_timing_approved(maintenance_timing_approved)
    );

    sdram_command_output_stage physical_stage (
        .clk(clk), .reset_n(reset_n), .cke_in(reset_n),
        .cmd_valid(cmd_valid), .cmd_ready(cmd_ready), .cmd_command(cmd_command),
        .cmd_bank(cmd_bank), .cmd_address(cmd_address), .dqm_in(2'b00),
        .cmd_accepted(cmd_accepted), .sdram_clk(), .sdram_cke(sdram_cke),
        .sdram_cs_n(sdram_cs_n), .sdram_ras_n(sdram_ras_n),
        .sdram_cas_n(sdram_cas_n), .sdram_we_n(sdram_we_n),
        .sdram_ba(sdram_ba), .sdram_a(sdram_a), .sdram_dqm(sdram_dqm)
    );

    sdram_command_scheduler scheduler (
        .clk(clk), .reset_n(reset_n), .host_request(host_request),
        .host_response(host_response), .initialization_done(reset_n),
        .init_cmd_valid(1'b0), .init_command(4'b0111), .init_bank(2'b00),
        .init_address(13'b0), .init_cmd_ready(),
        .host_timing_approved(host_timing_approved),
        .refresh_timing_approved(refresh_timing_approved),
        .maintenance_timing_approved(maintenance_timing_approved),
        .refresh_req_valid(1'b0), .refresh_req_ready(), .refresh_service_done(),
        .cmd_valid(cmd_valid), .cmd_ready(cmd_ready), .cmd_command(cmd_command),
        .cmd_bank(cmd_bank), .cmd_address(cmd_address),
        .dp_start_valid(dp_start_valid), .dp_start_ready(1'b1), .dp_is_write(),
        .dp_write_data(), .dp_write_strobe(), .dp_bank(), .dp_column(),
        .dp_done(dp_done), .dp_read_data(64'h1234), .dp_error(1'b0),
        .dp_write_burst_complete(1'b0), .scheduler_state(scheduler_state),
        .timing_violation(), .violation_code(), .violation_bank()
    );

    always @(posedge clk)
        if (reset_n && cmd_valid && cmd_ready)
            commands <= commands + 1;

    initial begin
        host_request = '0;
        host_request.response_ready = 1'b1;
        dp_done = 1'b0;
        repeat (2) @(posedge clk);
        @(negedge clk);
        reset_n = 1'b1;
        @(negedge clk);
        host_request.request_valid = 1'b1;
        host_request.read_not_write = 1'b1;
        host_request.address = {2'b00,13'h0001,9'h000};
        wait (host_response.request_ready);
        @(posedge clk);
        @(negedge clk);
        host_request.request_valid = 1'b0;
        wait (cmd_valid);
        if (cmd_command != COMMAND_ACTIVE) $fatal(1, "expected ACTIVE");
        @(posedge clk);
        #1;
        wait (dp_start_valid);
        wait (cmd_valid);
        if (cmd_command != COMMAND_READ) $fatal(1, "expected READ");
        @(posedge clk);
        #1;
        @(negedge clk);
        dp_done = 1'b1;
        @(posedge clk);
        @(negedge clk);
        dp_done = 1'b0;
        wait (host_response.response_valid);
        if (commands != 2) $fatal(1, "expected exactly two commands, observed %0d", commands);
        $display("PASS: approval-policy scheduler smoke completed");
        $finish;
    end

    initial begin
        #1000;
        $fatal(1, "approval-policy scheduler smoke timeout");
    end

    initial begin
        $dumpfile("sim/waveforms/phase6_6_approval_scheduler_smoke.vcd");
        $dumpvars(0, tb_sdram_approval_scheduler_smoke);
    end
endmodule
