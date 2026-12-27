`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

// Phase 6 is the sole command-source arbiter. The command-present state and
// pending_* registers form a one-entry command lock under downstream stalls.
module sdram_command_scheduler (
    input  logic                             clk,
    input  logic                             reset_n,
    input  host_request_t                    host_request,
    output host_response_t                   host_response,

    input  logic                             initialization_done,
    input  logic                             init_cmd_valid,
    input  sdram_command_t                   init_command,
    input  logic [SDRAM_BANK_ADDR_WIDTH-1:0] init_bank,
    input  logic [SDRAM_ADDR_PIN_WIDTH-1:0]  init_address,
    output logic                             init_cmd_ready,

    input  logic                             host_timing_approved,
    input  logic                             refresh_timing_approved,
    input  logic                             maintenance_timing_approved,

    input  logic                             refresh_req_valid,
    output logic                             refresh_req_ready,
    output logic                             refresh_service_done,

    output logic                             cmd_valid,
    input  logic                             cmd_ready,
    output sdram_command_t                   cmd_command,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0] cmd_bank,
    output logic [SDRAM_ADDR_PIN_WIDTH-1:0]  cmd_address,

    output logic                             dp_desc_valid,
    input  logic                             dp_desc_ready,
    output logic                             dp_desc_write,
    output logic [HOST_WRITE_DATA_WIDTH-1:0] dp_desc_write_data,
    output logic [HOST_WRITE_STROBE_WIDTH-1:0] dp_desc_write_strobe,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_desc_bank,
    output logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] dp_desc_column,
    input  logic                             dp_busy,
    output logic                             dp_cancel,
    output logic                             dp_column_fire,
    output logic                             dp_command_match,
    output logic                             dp_command_mismatch,
    output logic                             dp_cancel_rejected,
    output logic                             dp_protocol_error,
    // Compatibility aliases retained for the historical Phase 1–6.6 testbenches.
    output logic                             dp_start_valid,
    input  logic                             dp_start_ready,
    output logic                             dp_is_write,
    output logic [HOST_WRITE_DATA_WIDTH-1:0] dp_write_data,
    output logic [HOST_WRITE_STROBE_WIDTH-1:0] dp_write_strobe,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_bank,
    output logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] dp_column,
    input  logic                             dp_done,
    input  logic [HOST_READ_DATA_WIDTH-1:0]  dp_read_data,
    input  logic                             dp_error,
    input  logic                             dp_write_burst_complete,

    output logic [3:0]                       scheduler_state,
    output logic                             timing_violation,
    output timing_violation_t                violation_code,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0] violation_bank
);

    typedef enum logic [3:0] {
        SCH_ARBITRATE          = 4'd0,
        SCH_COMMAND_PRESENT    = 4'd1,
        SCH_HOST_CLASSIFY      = 4'd2,
        SCH_HOST_PRE_QUERY     = 4'd3,
        SCH_HOST_ACTIVE_QUERY  = 4'd4,
        SCH_HOST_COLUMN_QUERY  = 4'd5,
        SCH_DP_START           = 4'd6,
        SCH_DP_WAIT            = 4'd7,
        SCH_HOST_RESPONSE      = 4'd8,
        SCH_REFRESH_PRE_QUERY  = 4'd9,
        SCH_REFRESH_BANK_SCAN  = 4'd10,
        SCH_REFRESH_WAIT_IDLE  = 4'd11,
        SCH_REFRESH_AUTO_QUERY = 4'd12,
        SCH_REFRESH_RECOVERY   = 4'd13,
        SCH_TRAS_PRE_QUERY     = 4'd14,
        SCH_RESERVED           = 4'd15
    } scheduler_state_t;

    // The action says where the scheduler goes after the locked command fires.
    typedef enum logic [3:0] {
        ACTION_NONE             = 4'd0,
        ACTION_INIT              = 4'd1,
        ACTION_HOST_PRECHARGE    = 4'd2,
        ACTION_HOST_ACTIVE       = 4'd3,
        ACTION_HOST_COLUMN       = 4'd4,
        ACTION_REFRESH_PRE_ALL   = 4'd5,
        ACTION_REFRESH_PRE_BANK  = 4'd6,
        ACTION_REFRESH_AUTO      = 4'd7,
        ACTION_TRAS_PRECHARGE    = 4'd8
    } command_action_t;

    scheduler_state_t state;
    command_action_t pending_action;
    sdram_command_t pending_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] pending_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] pending_address;

    host_request_t stored_host;
    logic host_active;
    logic descriptor_active;
    logic transfer_active;
    logic descriptor_write;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] descriptor_bank;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] descriptor_column;
    logic [HOST_WRITE_DATA_WIDTH-1:0] descriptor_write_data;
    logic [HOST_WRITE_STROBE_WIDTH-1:0] descriptor_write_strobe;
    logic response_valid_reg;
    logic maintenance_preempt;
    logic descriptor_ready_effective;
    logic column_command_candidate;
    logic refresh_pending;
    logic refresh_service_done_reg;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] scan_bank;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] tras_bank;
    logic [HOST_READ_DATA_WIDTH-1:0] response_data;
    logic response_error;
    logic completion_seen;
    logic column_fire_seen;
    logic dp_duplicate_done;
    logic dp_illegal_done;
    logic dp_completion_valid;
    logic dp_completion_illegal;
    logic dp_completion_duplicate;

    logic decode_valid;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] decoded_bank;
    logic [SDRAM_ROW_ADDR_WIDTH-1:0] decoded_row;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] decoded_column;

    logic bank_request_valid;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] bank_request_bank;
    logic [SDRAM_ROW_ADDR_WIDTH-1:0] bank_request_row;
    logic bank_result_valid;
    bank_request_result_t bank_result;
    logic [SDRAM_BANK_COUNT-1:0] bank_active_vector;
    logic [SDRAM_BANK_COUNT*SDRAM_ROW_ADDR_WIDTH-1:0] bank_open_rows;

    logic [SDRAM_BANK_COUNT-1:0] tras_warning;
    logic [SDRAM_BANK_COUNT-1:0] tras_deadline;
    logic [SDRAM_BANK_COUNT*14-1:0] tras_age_vector;

    logic timing_command_allowed;
    timing_violation_t timing_code;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] timing_violation_bank;
    logic timing_refresh_recovery_done;

    logic timing_query_valid;
    sdram_command_t timing_proposed_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] timing_proposed_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] timing_proposed_address;

    logic command_fire;
    logic refresh_all_active;
    logic refresh_request_accept;
    logic bank_specific_precharge_violation;
    logic global_timing_wait;
    integer bank_index;

    sdram_address_decoder decoder (
        .address_valid(host_active),
        .logical_address(stored_host.address),
        .decode_valid(decode_valid),
        .bank_address(decoded_bank),
        .row_address(decoded_row),
        .column_address(decoded_column)
    );

    sdram_bank_manager bank_manager (
        .clk(clk),
        .reset_n(reset_n),
        .request_valid(bank_request_valid),
        .request_bank(bank_request_bank),
        .request_row(bank_request_row),
        .command_accepted(command_fire),
        .accepted_command(cmd_command),
        .accepted_bank(cmd_bank),
        .accepted_address(cmd_address),
        .request_result_valid(bank_result_valid),
        .request_result(bank_result),
        .selected_bank_state(),
        .selected_open_row(),
        .selected_bank_active(),
        .bank_active_vector(bank_active_vector),
        .bank_open_rows(bank_open_rows)
    );

    sdram_timing_controller timing_controller (
        .clk(clk),
        .reset_n(reset_n),
        .initialization_done(initialization_done),
        .query_valid(timing_query_valid),
        .proposed_command(timing_proposed_command),
        .proposed_bank(timing_proposed_bank),
        .proposed_address(timing_proposed_address),
        .command_accepted(command_fire),
        .accepted_command(cmd_command),
        .accepted_bank(cmd_bank),
        .accepted_address(cmd_address),
        .write_burst_complete(dp_write_burst_complete),
        .write_burst_bank(dp_bank),
        .command_allowed(timing_command_allowed),
        .timing_violation(timing_violation),
        .violation_code(timing_code),
        .violation_bank(timing_violation_bank),
        .bank_active_vector(),
        .bank_active_age_vector(),
        .bank_precharge_age_vector(),
        .global_timing_age_vector(),
        .bank_tras_max_age_vector(tras_age_vector),
        .bank_tras_max_warning(tras_warning),
        .bank_tras_max_deadline(tras_deadline),
        .refresh_recovery_done(timing_refresh_recovery_done)
    );

    // This query decoder depends on scheduler state and request/bank records
    // only. In particular, it does not read the timing controller's response.
    // Keeping the two directions separate avoids a combinational feedback loop.
    always_comb begin
        timing_query_valid = 1'b0;
        timing_proposed_command = COMMAND_NOP;
        timing_proposed_bank = '0;
        timing_proposed_address = '0;

        case (state)
            SCH_HOST_PRE_QUERY: begin
                timing_query_valid = 1'b1;
                timing_proposed_command = COMMAND_PRECHARGE;
                timing_proposed_bank = decoded_bank;
            end

            SCH_HOST_ACTIVE_QUERY: begin
                timing_query_valid = 1'b1;
                timing_proposed_command = COMMAND_ACTIVE;
                timing_proposed_bank = decoded_bank;
                timing_proposed_address = decoded_row;
            end

            SCH_HOST_COLUMN_QUERY: begin
                timing_query_valid = 1'b1;
                if (stored_host.read_not_write)
                    timing_proposed_command = COMMAND_READ;
                else
                    timing_proposed_command = COMMAND_WRITE;
                timing_proposed_bank = decoded_bank;
                timing_proposed_address[SDRAM_COLUMN_ADDR_WIDTH-1:0] = decoded_column;
            end

            SCH_REFRESH_PRE_QUERY: begin
                timing_query_valid = 1'b1;
                timing_proposed_command = COMMAND_PRECHARGE;
                timing_proposed_address[10] = 1'b1;
            end

            SCH_REFRESH_BANK_SCAN: begin
                if (bank_active_vector[scan_bank]) begin
                    timing_query_valid = 1'b1;
                    timing_proposed_command = COMMAND_PRECHARGE;
                    timing_proposed_bank = scan_bank;
                end
            end

            SCH_REFRESH_AUTO_QUERY: begin
                timing_query_valid = 1'b1;
                timing_proposed_command = COMMAND_AUTO_REFRESH;
            end

            SCH_TRAS_PRE_QUERY: begin
                if (bank_active_vector[tras_bank]) begin
                    timing_query_valid = 1'b1;
                    timing_proposed_command = COMMAND_PRECHARGE;
                    timing_proposed_bank = tras_bank;
                end
            end

            SCH_COMMAND_PRESENT: begin
                // Keep Phase 5 observing the registered command while it is
                // held at the output. Initialization bypasses normal timing
                // queries by design; Phase 2 owns its prescribed waits.
                if (pending_action != ACTION_INIT) begin
                    timing_query_valid = 1'b1;
                    timing_proposed_command = pending_command;
                    timing_proposed_bank = pending_bank;
                    timing_proposed_address = pending_address;
                end
            end

            default: begin
                // No timing query is made outside a command-decision state.
            end
        endcase
    end

    assign command_fire = cmd_valid && cmd_ready;
    assign cmd_valid = (state == SCH_COMMAND_PRESENT) && !dp_cancel;
    assign cmd_command = pending_command;
    assign cmd_bank = pending_bank;
    assign cmd_address = pending_address;

    assign init_cmd_ready = command_fire &&
                            (pending_action == ACTION_INIT);
    assign refresh_service_done = refresh_service_done_reg;
    assign refresh_req_ready = initialization_done && !refresh_pending;
    assign refresh_request_accept = refresh_req_valid && refresh_req_ready;
    assign refresh_all_active = |bank_active_vector;
    assign bank_request_valid = host_active;
    assign bank_request_bank = decoded_bank;
    assign bank_request_row = decoded_row;
    assign scheduler_state = state;
    assign violation_code = timing_code;
    assign violation_bank = timing_violation_bank;

    assign maintenance_preempt = refresh_pending || refresh_request_accept ||
        (tras_warning != '0) || (tras_deadline != '0);

    assign dp_desc_valid = (state == SCH_DP_START) && !maintenance_preempt &&
        !dp_protocol_error;
    assign dp_desc_write = !stored_host.read_not_write;
    assign dp_desc_write_data = stored_host.write_data;
    assign dp_desc_write_strobe = stored_host.write_strobe;
    assign dp_desc_bank = host_active ? decoded_bank : '0;
    assign dp_desc_column = host_active ? decoded_column : '0;
    assign dp_start_valid = dp_desc_valid;
    assign dp_is_write = dp_desc_write;
    assign dp_write_data = dp_desc_write_data;
    assign dp_write_strobe = dp_desc_write_strobe;
    assign dp_bank = dp_desc_bank;
    assign dp_column = dp_desc_column;
    assign descriptor_ready_effective =
        (dp_desc_ready === 1'b1) || (dp_start_ready === 1'b1);
    // The Phase 1-6.6 aliases remain accepted when dp_desc_ready is not connected.
    assign column_command_candidate = (state == SCH_COMMAND_PRESENT) &&
                                      (pending_action == ACTION_HOST_COLUMN);

    sdram_datapath_command_guard descriptor_command_guard (
        .candidate_valid(column_command_candidate),
        .command_ready(cmd_ready),
        .descriptor_valid(descriptor_active),
        .descriptor_write(descriptor_write),
        .descriptor_bank(descriptor_bank),
        .descriptor_column(descriptor_column),
        .command(pending_command),
        .command_bank(pending_bank),
        .command_address(pending_address),
        .command_match(dp_command_match),
        .command_mismatch(dp_command_mismatch),
        .column_fire(dp_column_fire)
    );
    sdram_datapath_completion_guard completion_guard (
        .dp_done(dp_done),
        .transfer_active(transfer_active),
        .column_fire_seen(column_fire_seen),
        .completion_seen(completion_seen),
        .completion_valid(dp_completion_valid),
        .illegal_done(dp_completion_illegal),
        .duplicate_done(dp_completion_duplicate)
    );
    assign dp_protocol_error = dp_completion_illegal ||
                               dp_completion_duplicate ||
                               dp_illegal_done || dp_duplicate_done;
    // Maintenance may cancel an armed descriptor before its column command is
    // offered. Once SCH_COMMAND_PRESENT is reached, cmd_valid is a ready/valid
    // offer and must remain asserted with a stable payload until acceptance.
    assign dp_cancel = descriptor_active && !transfer_active &&
        ((state == SCH_DP_START && maintenance_preempt) ||
         (state == SCH_COMMAND_PRESENT && dp_command_mismatch) ||
         ((state == SCH_DP_START) && dp_protocol_error && host_active));
    assign dp_cancel_rejected = transfer_active && maintenance_preempt;

    assign host_response.request_ready =
        (state == SCH_ARBITRATE) && !host_active && initialization_done &&
        !init_cmd_valid && !refresh_pending && !refresh_req_valid &&
        !response_valid_reg &&
        (tras_warning == '0) && (tras_deadline == '0) &&
        host_timing_approved;
    assign host_response.response_valid = response_valid_reg;
    assign host_response.read_data = response_data;
    assign host_response.error_status = response_error;

    assign bank_specific_precharge_violation =
        (timing_code == VIOL_T_RAS) ||
        (timing_code == VIOL_T_WR) ||
        (timing_code == VIOL_READ_PRECHARGE);
    assign global_timing_wait =
        (timing_code == VIOL_NOT_INITIALIZED) ||
        (timing_code == VIOL_T_RFC) ||
        (timing_code == VIOL_T_MRD) ||
        (timing_code == VIOL_T_REF);

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state <= SCH_ARBITRATE;
            pending_action <= ACTION_NONE;
            pending_command <= COMMAND_NOP;
            pending_bank <= '0;
            pending_address <= '0;
            stored_host <= '0;
            host_active <= 1'b0;
            descriptor_active <= 1'b0;
            transfer_active <= 1'b0;
            descriptor_write <= 1'b0;
            descriptor_bank <= '0;
            descriptor_column <= '0;
            descriptor_write_data <= '0;
            descriptor_write_strobe <= '0;
            response_valid_reg <= 1'b0;
            refresh_pending <= 1'b0;
            refresh_service_done_reg <= 1'b0;
            scan_bank <= '0;
            tras_bank <= '0;
            response_data <= '0;
            response_error <= 1'b0;
            completion_seen <= 1'b0;
            column_fire_seen <= 1'b0;
            dp_duplicate_done <= 1'b0;
            dp_illegal_done <= 1'b0;
        end else begin
            refresh_service_done_reg <= 1'b0;
            dp_duplicate_done <= 1'b0;
            dp_illegal_done <= 1'b0;

            if (dp_done && completion_seen)
                dp_duplicate_done <= 1'b1;
            if (dp_done && !transfer_active && !completion_seen)
                dp_illegal_done <= 1'b1;
            if (dp_column_fire)
                column_fire_seen <= 1'b1;
            if (dp_cancel)
                column_fire_seen <= 1'b0;

            if (response_valid_reg && host_request.response_ready) begin
                response_valid_reg <= 1'b0;
                stored_host <= '0;
                completion_seen <= 1'b0;
            end

            if (refresh_request_accept)
                refresh_pending <= 1'b1;

            case (state)
                SCH_ARBITRATE: begin
                    // Initialization owns command arbitration until Phase 2
                    // reports completion. Its command remains buffered here
                    // while the downstream command stage is stalled.
                    if (!initialization_done && init_cmd_valid) begin
                        pending_command <= init_command;
                        pending_bank <= init_bank;
                        pending_address <= init_address;
                        pending_action <= ACTION_INIT;
                        state <= SCH_COMMAND_PRESENT;
                    end else if ((tras_warning != '0) || (tras_deadline != '0)) begin
                        tras_bank <= '0;
                        if (tras_deadline != '0) begin
                            for (bank_index = SDRAM_BANK_COUNT-1;
                                 bank_index >= 0;
                                 bank_index = bank_index - 1)
                                if (tras_deadline[bank_index])
                                    tras_bank <= bank_index[SDRAM_BANK_ADDR_WIDTH-1:0];
                        end else begin
                            for (bank_index = SDRAM_BANK_COUNT-1;
                                 bank_index >= 0;
                                 bank_index = bank_index - 1)
                                if (tras_warning[bank_index])
                                    tras_bank <= bank_index[SDRAM_BANK_ADDR_WIDTH-1:0];
                        end
                        state <= SCH_TRAS_PRE_QUERY;
                    end else if (refresh_pending || refresh_request_accept) begin
                        scan_bank <= '0;
                        state <= SCH_REFRESH_PRE_QUERY;
                    end else if (host_active) begin
                        state <= SCH_HOST_CLASSIFY;
                    end else if (host_request.request_valid &&
                                 host_response.request_ready) begin
                        stored_host <= host_request;
                        if (host_request.address[1:0] != 2'b00) begin
                            response_data <= '0;
                            response_error <= 1'b1;
                            response_valid_reg <= 1'b1;
                            host_active <= 1'b0;
                            state <= SCH_ARBITRATE;
                        end else begin
                            host_active <= 1'b1;
                            state <= SCH_HOST_CLASSIFY;
                        end
                    end
                end

                SCH_COMMAND_PRESENT: begin
                    if (pending_action == ACTION_HOST_COLUMN &&
                        dp_protocol_error && !command_fire) begin
                        pending_action <= ACTION_NONE;
                        descriptor_active <= 1'b0;
                        host_active <= 1'b0;
                        response_data <= '0;
                        response_error <= 1'b1;
                        response_valid_reg <= 1'b1;
                        state <= SCH_ARBITRATE;
                    end else if (pending_action == ACTION_HOST_COLUMN &&
                                 dp_command_mismatch) begin
                        pending_action <= ACTION_NONE;
                        descriptor_active <= 1'b0;
                        transfer_active <= 1'b0;
                        host_active <= 1'b0;
                        response_data <= '0;
                        response_error <= 1'b1;
                        response_valid_reg <= 1'b1;
                        state <= SCH_ARBITRATE;
                    end else if (command_fire) begin
                        pending_action <= ACTION_NONE;
                        case (pending_action)
                            ACTION_INIT:
                                state <= SCH_ARBITRATE;

                            ACTION_HOST_PRECHARGE:
                                state <= SCH_HOST_ACTIVE_QUERY;

                            ACTION_HOST_ACTIVE:
                                state <= SCH_HOST_COLUMN_QUERY;

                            ACTION_HOST_COLUMN:
                                begin
                                    descriptor_active <= 1'b0;
                                    transfer_active <= 1'b1;
                                    completion_seen <= 1'b0;
                                    state <= SCH_DP_WAIT;
                                end

                            ACTION_REFRESH_PRE_ALL:
                                state <= SCH_REFRESH_WAIT_IDLE;

                            ACTION_REFRESH_PRE_BANK: begin
                                scan_bank <= '0;
                                state <= SCH_REFRESH_PRE_QUERY;
                            end

                            ACTION_REFRESH_AUTO:
                                state <= SCH_REFRESH_RECOVERY;

                            ACTION_TRAS_PRECHARGE:
                                state <= SCH_ARBITRATE;

                            default:
                                state <= SCH_ARBITRATE;
                        endcase
                    end
                end

                SCH_HOST_CLASSIFY: begin
                    if (bank_result_valid) begin
                        case (bank_result)
                            BANK_CLASS_IDLE:
                                state <= SCH_HOST_ACTIVE_QUERY;
                            BANK_CLASS_ROW_HIT:
                                state <= SCH_HOST_COLUMN_QUERY;
                            default:
                                state <= SCH_HOST_PRE_QUERY;
                        endcase
                    end
                end

                SCH_HOST_PRE_QUERY: begin
                    if (maintenance_preempt) begin
                        state <= SCH_ARBITRATE;
                    end else if (host_timing_approved && timing_query_valid &&
                        timing_command_allowed) begin
                        pending_command <= timing_proposed_command;
                        pending_bank <= timing_proposed_bank;
                        pending_address <= timing_proposed_address;
                        pending_action <= ACTION_HOST_PRECHARGE;
                        state <= SCH_COMMAND_PRESENT;
                    end
                end

                SCH_HOST_ACTIVE_QUERY: begin
                    if (maintenance_preempt) begin
                        state <= SCH_ARBITRATE;
                    end else if (host_timing_approved && timing_query_valid &&
                        timing_command_allowed) begin
                        pending_command <= timing_proposed_command;
                        pending_bank <= timing_proposed_bank;
                        pending_address <= timing_proposed_address;
                        pending_action <= ACTION_HOST_ACTIVE;
                        state <= SCH_COMMAND_PRESENT;
                    end else if (timing_code == VIOL_T_REF &&
                                 (refresh_pending || refresh_request_accept)) begin
                        // Phase 5 has reached tREFI before this host command
                        // could be issued. Keep the captured request and
                        // service refresh before reclassifying it.
                        state <= SCH_ARBITRATE;
                    end
                end

                SCH_HOST_COLUMN_QUERY: begin
                    if (maintenance_preempt) begin
                        state <= SCH_ARBITRATE;
                    end else if (host_timing_approved && timing_query_valid &&
                        timing_command_allowed) begin
                        pending_command <= timing_proposed_command;
                        pending_bank <= timing_proposed_bank;
                        pending_address <= timing_proposed_address;
                        pending_action <= ACTION_HOST_COLUMN;
                        state <= SCH_DP_START;
                    end else if (timing_code == VIOL_T_REF &&
                                 (refresh_pending || refresh_request_accept)) begin
                        // Preserve the accepted host request, but let the
                        // refresh service close/reopen banks before retrying.
                        state <= SCH_ARBITRATE;
                    end
                end

                SCH_DP_START: begin
                    if (dp_protocol_error) begin
                        descriptor_active <= 1'b0;
                        host_active <= 1'b0;
                        response_data <= '0;
                        response_error <= 1'b1;
                        response_valid_reg <= 1'b1;
                        state <= SCH_ARBITRATE;
                    end else if (maintenance_preempt) begin
                        pending_action <= ACTION_NONE;
                        descriptor_active <= 1'b0;
                        state <= SCH_ARBITRATE;
                    end else if (dp_desc_valid && descriptor_ready_effective) begin
                        descriptor_active <= 1'b1;
                        descriptor_write <= dp_desc_write;
                        descriptor_bank <= dp_desc_bank;
                        descriptor_column <= dp_desc_column;
                        descriptor_write_data <= dp_desc_write_data;
                        descriptor_write_strobe <= dp_desc_write_strobe;
                        state <= SCH_COMMAND_PRESENT;
                    end
                end

                SCH_DP_WAIT: begin
                    if (dp_protocol_error) begin
                        transfer_active <= 1'b0;
                        host_active <= 1'b0;
                        response_data <= '0;
                        response_error <= 1'b1;
                        response_valid_reg <= 1'b1;
                        state <= SCH_ARBITRATE;
                    end else if (dp_completion_valid) begin
                        if (stored_host.read_not_write && !dp_error)
                            response_data <= dp_read_data;
                        else
                            response_data <= '0;
                        response_error <= dp_error;
                        host_active <= 1'b0;
                        transfer_active <= 1'b0;
                        completion_seen <= 1'b1;
                        response_valid_reg <= 1'b1;
                        state <= SCH_ARBITRATE;
                    end
                end

                SCH_HOST_RESPONSE: begin
                    if (host_request.response_ready) begin
                        stored_host <= '0;
                        state <= SCH_ARBITRATE;
                    end
                end

                SCH_REFRESH_PRE_QUERY: begin
                    if ((tras_warning != '0) || (tras_deadline != '0)) begin
                        state <= SCH_ARBITRATE;
                    end else if (maintenance_timing_approved && timing_query_valid &&
                        timing_command_allowed) begin
                        pending_command <= timing_proposed_command;
                        pending_bank <= timing_proposed_bank;
                        pending_address <= timing_proposed_address;
                        pending_action <= ACTION_REFRESH_PRE_ALL;
                        state <= SCH_COMMAND_PRESENT;
                    end else if (timing_query_valid &&
                                 bank_specific_precharge_violation) begin
                        scan_bank <= '0;
                        state <= SCH_REFRESH_BANK_SCAN;
                    end
                end

                SCH_REFRESH_BANK_SCAN: begin
                    if ((tras_warning != '0) || (tras_deadline != '0)) begin
                        state <= SCH_ARBITRATE;
                    end else if (!bank_active_vector[scan_bank]) begin
                        if (scan_bank == SDRAM_BANK_COUNT-1) begin
                            scan_bank <= '0;
                            state <= SCH_REFRESH_PRE_QUERY;
                        end else begin
                            scan_bank <= scan_bank + 1'b1;
                        end
                    end else if (maintenance_timing_approved &&
                                 timing_query_valid && timing_command_allowed) begin
                        pending_command <= timing_proposed_command;
                        pending_bank <= timing_proposed_bank;
                        pending_address <= timing_proposed_address;
                        pending_action <= ACTION_REFRESH_PRE_BANK;
                        state <= SCH_COMMAND_PRESENT;
                    end else if (maintenance_timing_approved &&
                                 timing_query_valid && !global_timing_wait) begin
                        if (scan_bank == SDRAM_BANK_COUNT-1) begin
                            scan_bank <= '0;
                            state <= SCH_REFRESH_PRE_QUERY;
                        end else begin
                            scan_bank <= scan_bank + 1'b1;
                        end
                    end
                end

                SCH_REFRESH_WAIT_IDLE: begin
                    if (!refresh_all_active)
                        state <= SCH_REFRESH_AUTO_QUERY;
                end

                SCH_REFRESH_AUTO_QUERY: begin
                    if (!refresh_all_active && refresh_timing_approved &&
                        timing_query_valid && timing_command_allowed) begin
                        pending_command <= timing_proposed_command;
                        pending_bank <= timing_proposed_bank;
                        pending_address <= timing_proposed_address;
                        pending_action <= ACTION_REFRESH_AUTO;
                        state <= SCH_COMMAND_PRESENT;
                    end
                end

                SCH_REFRESH_RECOVERY: begin
                    if (timing_refresh_recovery_done) begin
                        refresh_service_done_reg <= 1'b1;
                        refresh_pending <= 1'b0;
                        if (host_active)
                            state <= SCH_HOST_CLASSIFY;
                        else
                            state <= SCH_ARBITRATE;
                    end
                end

                SCH_TRAS_PRE_QUERY: begin
                    if (!bank_active_vector[tras_bank]) begin
                        state <= SCH_ARBITRATE;
                    end else if (maintenance_timing_approved &&
                                 timing_query_valid && timing_command_allowed) begin
                        pending_command <= timing_proposed_command;
                        pending_bank <= timing_proposed_bank;
                        pending_address <= timing_proposed_address;
                        pending_action <= ACTION_TRAS_PRECHARGE;
                        state <= SCH_COMMAND_PRESENT;
                    end
                end

                default: begin
                    state <= SCH_ARBITRATE;
                    pending_action <= ACTION_NONE;
                end
            endcase
        end
    end

endmodule

// Phase 7.1.4 completion guard. This module has no physical datapath
// behavior; it proves that a completion is legal and exactly once.
module sdram_datapath_completion_guard (
    input  logic dp_done,
    input  logic transfer_active,
    input  logic column_fire_seen,
    input  logic completion_seen,
    output logic completion_valid,
    output logic illegal_done,
    output logic duplicate_done
);
    assign illegal_done = dp_done && !completion_seen &&
                          (!transfer_active || !column_fire_seen);
    assign duplicate_done = dp_done && completion_seen;
    assign completion_valid = dp_done && transfer_active &&
                             column_fire_seen && !completion_seen;
endmodule

// Combinational guard shared by the scheduler's physical command gate and the
// Phase 7.1 unit regression. It deliberately does not update timing or bank
// state; only the accepted-command handshake does that in Phase 5.
module sdram_datapath_command_guard (
    input  logic                             candidate_valid,
    input  logic                             command_ready,
    input  logic                             descriptor_valid,
    input  logic                             descriptor_write,
    input  logic [SDRAM_BANK_ADDR_WIDTH-1:0] descriptor_bank,
    input  logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] descriptor_column,
    input  logic [3:0]                       command,
    input  logic [SDRAM_BANK_ADDR_WIDTH-1:0] command_bank,
    input  logic [SDRAM_ADDR_PIN_WIDTH-1:0]  command_address,
    output logic                             command_match,
    output logic                             command_mismatch,
    output logic                             column_fire
);

    import sdram_pkg::*;

    logic command_is_write;
    logic command_is_column;

    assign command_is_write = (command == COMMAND_WRITE);
    assign command_is_column = (command == COMMAND_READ) ||
                               (command == COMMAND_WRITE);

    assign command_match = candidate_valid && descriptor_valid &&
        command_is_column && (descriptor_write == command_is_write) &&
        (descriptor_bank == command_bank) &&
        (descriptor_column == command_address[SDRAM_COLUMN_ADDR_WIDTH-1:0]) &&
        (command_address[SDRAM_ADDR_PIN_WIDTH-1:SDRAM_COLUMN_ADDR_WIDTH] == '0);
    assign command_mismatch = candidate_valid && !command_match;
    assign column_fire = candidate_valid && command_ready && command_match;

endmodule
