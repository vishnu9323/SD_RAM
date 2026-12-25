`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

// Compatibility wrapper retained to replay the exact Phase 6.5 top-boundary
// test. New integration uses sdram_controller_top with internal approval
// policy and the physical command output stage.
module sdram_controller_top (
    input  logic                               clk,
    input  logic                               reset_n,
    input  logic                               init_start,
    input  host_request_t                      host_request,
    output host_response_t                     host_response,
    input  logic                               host_timing_approved,
    input  logic                               refresh_timing_approved,
    input  logic                               maintenance_timing_approved,
    output logic                               cke,
    output logic                               init_busy,
    output logic                               initialization_done,
    output logic                               cmd_valid,
    input  logic                               cmd_ready,
    output sdram_command_t                     cmd_command,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0]   cmd_bank,
    output logic [SDRAM_ADDR_PIN_WIDTH-1:0]    cmd_address,
    input  logic                               dp_busy,
    output logic                               dp_start_valid,
    input  logic                               dp_start_ready,
    output logic                               dp_is_write,
    output logic [HOST_WRITE_DATA_WIDTH-1:0]   dp_write_data,
    output logic [HOST_WRITE_STROBE_WIDTH-1:0] dp_write_strobe,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0]   dp_bank,
    output logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] dp_column,
    input  logic                               dp_done,
    input  logic [HOST_READ_DATA_WIDTH-1:0]    dp_read_data,
    input  logic                               dp_error,
    input  logic                               dp_write_burst_complete,
    output logic [31:0]                        refresh_pending_request_count,
    output logic                               refresh_request_overflow,
    output logic [3:0]                         scheduler_state,
    output logic                               timing_violation,
    output timing_violation_t                  violation_code,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0]   violation_bank
);

    logic init_cmd_valid;
    sdram_command_t init_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] init_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] init_address;
    logic init_cmd_ready;
    logic refresh_req_valid;
    logic refresh_req_ready;
    logic refresh_service_done;
    logic refresh_command_accepted;

    sdram_init initialization_controller (
        .clk(clk), .reset_n(reset_n), .init_start(init_start),
        .cmd_ready(init_cmd_ready), .cke(cke), .cmd_valid(init_cmd_valid),
        .cmd(init_command), .cmd_addr(init_address), .cmd_ba(init_bank),
        .init_busy(init_busy), .init_done(initialization_done)
    );

    sdram_command_scheduler command_scheduler (
        .clk(clk), .reset_n(reset_n), .host_request(host_request),
        .host_response(host_response), .initialization_done(initialization_done),
        .init_cmd_valid(init_cmd_valid), .init_command(init_command),
        .init_bank(init_bank), .init_address(init_address), .init_cmd_ready(init_cmd_ready),
        .host_timing_approved(host_timing_approved),
        .refresh_timing_approved(refresh_timing_approved),
        .maintenance_timing_approved(maintenance_timing_approved),
        .refresh_req_valid(refresh_req_valid), .refresh_req_ready(refresh_req_ready),
        .refresh_service_done(refresh_service_done), .cmd_valid(cmd_valid),
        .cmd_ready(cmd_ready), .cmd_command(cmd_command), .cmd_bank(cmd_bank),
        .cmd_address(cmd_address), .dp_start_valid(dp_start_valid),
        .dp_start_ready(dp_start_ready), .dp_is_write(dp_is_write),
        .dp_busy(dp_busy),
        .dp_write_data(dp_write_data), .dp_write_strobe(dp_write_strobe),
        .dp_bank(dp_bank), .dp_column(dp_column), .dp_done(dp_done),
        .dp_read_data(dp_read_data), .dp_error(dp_error),
        .dp_write_burst_complete(dp_write_burst_complete),
        .scheduler_state(scheduler_state), .timing_violation(timing_violation),
        .violation_code(violation_code), .violation_bank(violation_bank)
    );

    assign refresh_command_accepted = initialization_done && cmd_valid &&
        cmd_ready && (cmd_command == COMMAND_AUTO_REFRESH);

    sdram_periodic_refresh_controller periodic_refresh_controller (
        .clk(clk), .reset_n(reset_n), .initialization_done(initialization_done),
        .refresh_req_valid(refresh_req_valid), .refresh_req_ready(refresh_req_ready),
        .refresh_service_done(refresh_service_done),
        .refresh_command_accepted(refresh_command_accepted),
        .pending_request_count(refresh_pending_request_count),
        .refresh_request_overflow(refresh_request_overflow)
    );

endmodule
