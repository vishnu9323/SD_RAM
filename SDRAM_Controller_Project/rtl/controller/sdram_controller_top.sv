`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

// Integrated SDR SDRAM controller. Approval class grants are generated from
// reset/init/scheduler state; Phase 5 remains the timing-legality authority.
module sdram_controller_top #(
    parameter int unsigned INIT_POWERUP_DELAY_CYCLES =
        sdram_timing_pkg::POWERUP_DELAY_CYCLES
) (
    input  logic                               clk,
    input  logic                               reset_n,
    input  logic                               init_start,

    input  host_request_t                      host_request,
    output host_response_t                     host_response,

    output logic                               host_timing_approved,
    output logic                               refresh_timing_approved,
    output logic                               maintenance_timing_approved,

    output logic                               cke,
    output logic                               init_busy,
    output logic                               initialization_done,

    output logic                               cmd_valid,
    output logic                               cmd_ready,
    output sdram_command_t                     cmd_command,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0]   cmd_bank,
    output logic [SDRAM_ADDR_PIN_WIDTH-1:0]    cmd_address,
    output logic                               command_issued,

    output logic                               sdram_clk,
    output logic                               sdram_cs_n,
    output logic                               sdram_ras_n,
    output logic                               sdram_cas_n,
    output logic                               sdram_we_n,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0]   sdram_ba,
    output logic [SDRAM_ADDR_PIN_WIDTH-1:0]    sdram_a,
    output logic [1:0]                        datapath_dqm,
    output logic [1:0]                         sdram_dqm,
    inout  wire [SDRAM_DATA_WIDTH-1:0]         sdram_dq,

    output logic                               dp_desc_valid,
    output logic                               dp_desc_ready,
    output logic                               dp_desc_write,
    output logic [HOST_WRITE_DATA_WIDTH-1:0]   dp_desc_write_data,
    output logic [HOST_WRITE_STROBE_WIDTH-1:0] dp_desc_write_strobe,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0]   dp_desc_bank,
    output logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] dp_desc_column,
    output logic                               dp_busy,
    output logic                               dp_cancel,
    output logic                               dp_column_fire,
    output logic                               dp_command_match,
    output logic                               dp_command_mismatch,
    output logic                               dp_cancel_rejected,
    output logic                               dp_protocol_error,
    // Deprecated aliases retained so the historical top-level regression still compiles.
    output logic                               dp_start_valid,
    input  logic                               dp_start_ready,
    output logic                               dp_is_write,
    output logic [HOST_WRITE_DATA_WIDTH-1:0]   dp_write_data,
    output logic [HOST_WRITE_STROBE_WIDTH-1:0] dp_write_strobe,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0]   dp_bank,
    output logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] dp_column,
    output logic                               dp_done,
    output logic [HOST_READ_DATA_WIDTH-1:0]    dp_read_data,
    output logic                               dp_error,
    output logic                               dp_write_burst_complete,

    output logic [31:0]                        refresh_pending_request_count,
    output logic                               refresh_request_overflow,

    output logic [3:0]                         scheduler_state,
    output logic                               timing_violation,
    output timing_violation_t                  violation_code,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0]   violation_bank
);

    logic init_cmd_valid;
    logic init_cke;
    sdram_command_t init_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] init_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] init_address;
    logic init_cmd_ready;

    logic refresh_req_valid;
    logic refresh_req_ready;
    logic refresh_service_done;
    logic refresh_command_accepted;
    logic physical_cmd_ready;

    logic descriptor_release_valid;
    logic descriptor_stored_write;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] descriptor_stored_bank;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] descriptor_stored_column;
    logic [HOST_WRITE_DATA_WIDTH-1:0] descriptor_stored_write_data;
    logic [HOST_WRITE_STROBE_WIDTH-1:0] descriptor_stored_write_strobe;
    logic descriptor_cancel_accepted;
    logic descriptor_cancel_rejected;
    logic scheduler_cancel_rejected;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_write_burst_bank;
    logic datapath_write_command_valid;

    wire [SDRAM_DATA_WIDTH-1:0] dp_dq_out;
    wire [SDRAM_DATA_WIDTH-1:0] dp_dq_in;
    wire dp_dq_oe;

    assign sdram_dq = (reset_n && dp_dq_oe)
        ? dp_dq_out
        : {SDRAM_DATA_WIDTH{1'bz}};
    assign dp_dq_in = sdram_dq;
    assign dp_error = 1'b0;
    assign datapath_write_command_valid =
        cmd_valid && !dp_cancel && dp_command_match &&
        (cmd_command == COMMAND_WRITE);

    sdram_datapath datapath_engine (
        .clk(clk),
        .reset_n(reset_n),
        .descriptor_busy(dp_busy),
        .descriptor_write(descriptor_stored_write),
        .descriptor_bank(descriptor_stored_bank),
        .descriptor_write_data(descriptor_stored_write_data),
        .descriptor_write_strobe(descriptor_stored_write_strobe),
        .dp_dq_in(dp_dq_in),
        .write_command_valid(datapath_write_command_valid),
        .dp_column_fire(dp_column_fire),
        .dp_dq_out(dp_dq_out),
        .dp_dq_oe(dp_dq_oe),
        .dp_dqm(datapath_dqm),
        .dp_write_burst_complete(dp_write_burst_complete),
        .dp_write_burst_bank(dp_write_burst_bank),
        .dp_read_data(dp_read_data),
        .dp_done(dp_done)
    );

    sdram_datapath_descriptor datapath_descriptor (
        .clk(clk),
        .reset_n(reset_n),
        .dp_desc_valid(dp_desc_valid),
        .dp_desc_ready(dp_desc_ready),
        .dp_desc_write(dp_desc_write),
        .dp_desc_bank(dp_desc_bank),
        .dp_desc_column(dp_desc_column),
        .dp_desc_write_data(dp_desc_write_data),
        .dp_desc_write_strobe(dp_desc_write_strobe),
        .dp_busy(dp_busy),
        .dp_stored_write(descriptor_stored_write),
        .dp_stored_bank(descriptor_stored_bank),
        .dp_stored_column(descriptor_stored_column),
        .dp_stored_write_data(descriptor_stored_write_data),
        .dp_stored_write_strobe(descriptor_stored_write_strobe),
        .dp_cancel(dp_cancel),
        .dp_column_fire(dp_column_fire),
        .dp_cancel_accepted(descriptor_cancel_accepted),
        .dp_cancel_rejected(descriptor_cancel_rejected),
        .release_valid(descriptor_release_valid)
    );

    assign descriptor_release_valid = dp_done || descriptor_cancel_accepted;
    assign dp_cancel_rejected = scheduler_cancel_rejected ||
                                descriptor_cancel_rejected;

    sdram_init #(
        .POWERUP_DELAY_CYCLES(INIT_POWERUP_DELAY_CYCLES)
    ) initialization_controller (
        .clk(clk),
        .reset_n(reset_n),
        .init_start(init_start),
        .cmd_ready(init_cmd_ready),
        .cke(init_cke),
        .cmd_valid(init_cmd_valid),
        .cmd(init_command),
        .cmd_addr(init_address),
        .cmd_ba(init_bank),
        .init_busy(init_busy),
        .init_done(initialization_done)
    );

    sdram_command_scheduler command_scheduler (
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
        .dp_desc_valid(dp_desc_valid),
        .dp_desc_ready(dp_desc_ready),
        .dp_desc_write(dp_desc_write),
        .dp_desc_write_data(dp_desc_write_data),
        .dp_desc_write_strobe(dp_desc_write_strobe),
        .dp_desc_bank(dp_desc_bank),
        .dp_desc_column(dp_desc_column),
        .dp_busy(dp_busy),
        .dp_cancel(dp_cancel),
        .dp_column_fire(dp_column_fire),
        .dp_command_match(dp_command_match),
        .dp_command_mismatch(dp_command_mismatch),
        .dp_cancel_rejected(scheduler_cancel_rejected),
        .dp_protocol_error(dp_protocol_error),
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

    sdram_command_approval_policy command_approval_policy (
        .reset_n(reset_n),
        .initialization_done(initialization_done),
        .scheduler_state(scheduler_state),
        .host_timing_approved(host_timing_approved),
        .refresh_timing_approved(refresh_timing_approved),
        .maintenance_timing_approved(maintenance_timing_approved)
    );

    sdram_command_output_stage physical_command_stage (
        .clk(clk),
        .reset_n(reset_n),
        .cke_in(init_cke),
        .cmd_valid(cmd_valid && !dp_cancel),
        .cmd_ready(physical_cmd_ready),
        .cmd_command(cmd_command),
        .cmd_bank(cmd_bank),
        .cmd_address(cmd_address),
        .dqm_in(datapath_dqm),
        .cmd_accepted(command_issued),
        .sdram_clk(sdram_clk),
        .sdram_cke(cke),
        .sdram_cs_n(sdram_cs_n),
        .sdram_ras_n(sdram_ras_n),
        .sdram_cas_n(sdram_cas_n),
        .sdram_we_n(sdram_we_n),
        .sdram_ba(sdram_ba),
        .sdram_a(sdram_a),
        .sdram_dqm(sdram_dqm)
    );

    // A column command is physically presented only when its descriptor is
    // armed and matching, and never on a cycle where the scheduler cancels it.
    assign cmd_ready = physical_cmd_ready && !dp_cancel;

    assign refresh_command_accepted = initialization_done && command_issued &&
        (cmd_command == COMMAND_AUTO_REFRESH);

    sdram_periodic_refresh_controller periodic_refresh_controller (
        .clk(clk),
        .reset_n(reset_n),
        .initialization_done(initialization_done),
        .refresh_req_valid(refresh_req_valid),
        .refresh_req_ready(refresh_req_ready),
        .refresh_service_done(refresh_service_done),
        .refresh_command_accepted(refresh_command_accepted),
        .pending_request_count(refresh_pending_request_count),
        .refresh_request_overflow(refresh_request_overflow)
    );

endmodule
