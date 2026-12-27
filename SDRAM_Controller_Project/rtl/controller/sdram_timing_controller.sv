`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

module sdram_timing_controller (
    input  logic                         clk,
    input  logic                         reset_n,
    input  logic                         initialization_done,

    input  logic                         query_valid,
    input  sdram_command_t               proposed_command,
    input  logic [SDRAM_BANK_ADDR_WIDTH-1:0] proposed_bank,
    input  logic [SDRAM_ADDR_PIN_WIDTH-1:0] proposed_address,

    input  logic                         command_accepted,
    input  sdram_command_t               accepted_command,
    input  logic [SDRAM_BANK_ADDR_WIDTH-1:0] accepted_bank,
    input  logic [SDRAM_ADDR_PIN_WIDTH-1:0] accepted_address,

    input  logic                         write_burst_complete,
    input  logic [SDRAM_BANK_ADDR_WIDTH-1:0] write_burst_bank,

    output logic                         command_allowed,
    output logic                         timing_violation,
    output timing_violation_t            violation_code,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0] violation_bank,

    output logic [SDRAM_BANK_COUNT-1:0]  bank_active_vector,
    output logic [31:0]                  bank_active_age_vector,
    output logic [31:0]                  bank_precharge_age_vector,
    output logic [31:0]                  global_timing_age_vector,
    output logic [SDRAM_BANK_COUNT*14-1:0] bank_tras_max_age_vector,
    output logic [SDRAM_BANK_COUNT-1:0]  bank_tras_max_warning,
    output logic [SDRAM_BANK_COUNT-1:0]  bank_tras_max_deadline,
    output logic                         refresh_recovery_done
);

    localparam int unsigned AGE_WIDTH = 8;
    localparam logic [AGE_WIDTH-1:0] AGE_SATURATION = 8'hFF;
    localparam int unsigned TRAS_MAX_AGE_WIDTH = 14;
    localparam int unsigned TRAS_MAX_CYCLES =
        (TRAS_MAX_NS * 1000 + TARGET_CLOCK_PERIOD_PS - 1) / TARGET_CLOCK_PERIOD_PS;
    // Sized for the integrated top's fixed datapath, policy grants, and
    // zero-backpressure command stage; generic scheduler inputs remain unbounded.
    localparam int unsigned TRAS_WARNING_LEAD_CYCLES = 32;
    localparam int unsigned TRAS_WARNING_CYCLES =
        (TRAS_MAX_CYCLES > TRAS_WARNING_LEAD_CYCLES)
            ? TRAS_MAX_CYCLES - TRAS_WARNING_LEAD_CYCLES
            : 0;
    localparam logic [TRAS_MAX_AGE_WIDTH-1:0] TRAS_MAX_AGE_SATURATION = 14'h3FFF;

    logic bank_active [0:SDRAM_BANK_COUNT-1];

    logic [AGE_WIDTH-1:0] bank_active_age [0:SDRAM_BANK_COUNT-1];
    logic bank_active_age_valid [0:SDRAM_BANK_COUNT-1];

    logic [AGE_WIDTH-1:0] bank_precharge_age [0:SDRAM_BANK_COUNT-1];
    logic bank_precharge_age_valid [0:SDRAM_BANK_COUNT-1];

    logic [AGE_WIDTH-1:0] bank_read_age [0:SDRAM_BANK_COUNT-1];
    logic bank_read_age_valid [0:SDRAM_BANK_COUNT-1];

    logic [AGE_WIDTH-1:0] bank_write_age [0:SDRAM_BANK_COUNT-1];
    logic bank_write_age_valid [0:SDRAM_BANK_COUNT-1];

    logic [AGE_WIDTH-1:0] bank_write_data_age [0:SDRAM_BANK_COUNT-1];
    logic bank_write_data_valid [0:SDRAM_BANK_COUNT-1];
    logic bank_write_pending [0:SDRAM_BANK_COUNT-1];

    logic [AGE_WIDTH-1:0] global_active_age;
    logic global_active_age_valid;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] global_active_bank;

    logic [TRAS_MAX_AGE_WIDTH-1:0] bank_tras_max_age [0:SDRAM_BANK_COUNT-1];

    logic [AGE_WIDTH-1:0] global_refresh_age;
    logic global_refresh_age_valid;

    logic [AGE_WIDTH-1:0] global_mrd_age;
    logic global_mrd_age_valid;

    logic [9:0] refresh_deadline_age;

    integer comb_bank_index;
    integer sequential_bank_index;

    always @(*) begin
        command_allowed = 1'b0;
        timing_violation = 1'b0;
        violation_code = VIOL_NONE;
        violation_bank = '0;
        bank_active_vector = '0;
        bank_active_age_vector = '0;
        bank_precharge_age_vector = '0;
        global_timing_age_vector = '0;
        bank_tras_max_age_vector = '0;
        bank_tras_max_warning = '0;
        bank_tras_max_deadline = '0;
        refresh_recovery_done = 1'b0;

        if (global_refresh_age_valid &&
            global_refresh_age >= TRFC_CYCLES)
            refresh_recovery_done = 1'b1;

        for (comb_bank_index = 0; comb_bank_index < SDRAM_BANK_COUNT; comb_bank_index = comb_bank_index + 1) begin
            bank_active_vector[comb_bank_index] = bank_active[comb_bank_index];
            bank_active_age_vector[comb_bank_index*8 +: 8] = bank_active_age[comb_bank_index];
            bank_precharge_age_vector[comb_bank_index*8 +: 8] = bank_precharge_age[comb_bank_index];
            bank_tras_max_age_vector[comb_bank_index*TRAS_MAX_AGE_WIDTH +: TRAS_MAX_AGE_WIDTH] =
                bank_tras_max_age[comb_bank_index];
            bank_tras_max_warning[comb_bank_index] = bank_active[comb_bank_index] &&
                bank_tras_max_age[comb_bank_index] >= TRAS_WARNING_CYCLES;
            bank_tras_max_deadline[comb_bank_index] = bank_active[comb_bank_index] &&
                bank_tras_max_age[comb_bank_index] >= TRAS_MAX_CYCLES;
        end

        global_timing_age_vector[7:0] = global_active_age;
        global_timing_age_vector[15:8] = global_refresh_age;
        global_timing_age_vector[23:16] = global_mrd_age;
        global_timing_age_vector[31:24] = refresh_deadline_age[9:2];

        if (!query_valid) begin
            command_allowed = 1'b0;
            violation_code = VIOL_NONE;
            timing_violation = 1'b0;
        end else begin
            violation_code = VIOL_NONE;

            if (!initialization_done) begin
                violation_code = VIOL_NOT_INITIALIZED;
                violation_bank = proposed_bank;
            end else if (refresh_deadline_age >= TREFI_CYCLES &&
                         proposed_command != COMMAND_NOP &&
                         proposed_command != COMMAND_INHIBIT &&
                         proposed_command != COMMAND_BURST_TERM &&
                         proposed_command != COMMAND_PRECHARGE &&
                         proposed_command != COMMAND_AUTO_REFRESH) begin
                violation_code = VIOL_T_REF;
                violation_bank = proposed_bank;
            end else if (global_mrd_age_valid &&
                         global_mrd_age < TMRD_CYCLES &&
                         proposed_command != COMMAND_NOP &&
                         proposed_command != COMMAND_INHIBIT) begin
                violation_code = VIOL_T_MRD;
                violation_bank = proposed_bank;
            end else if (global_refresh_age_valid &&
                         global_refresh_age < TRFC_CYCLES &&
                         proposed_command != COMMAND_NOP &&
                         proposed_command != COMMAND_INHIBIT) begin
                violation_code = VIOL_T_RFC;
                violation_bank = proposed_bank;
            end else begin
                case (proposed_command)
                    COMMAND_ACTIVE: begin
                        if (bank_active[proposed_bank]) begin
                            violation_code = VIOL_BANK_ALREADY_ACTIVE;
                            violation_bank = proposed_bank;
                        end else if (bank_precharge_age_valid[proposed_bank] &&
                                     bank_precharge_age[proposed_bank] < TRP_CYCLES) begin
                            violation_code = VIOL_T_RP;
                            violation_bank = proposed_bank;
                        end else if (bank_active_age_valid[proposed_bank] &&
                                     bank_active_age[proposed_bank] < TRC_CYCLES) begin
                            violation_code = VIOL_T_RC;
                            violation_bank = proposed_bank;
                        end else if (global_active_age_valid &&
                                    global_active_bank != proposed_bank &&
                                    global_active_age < TRRD_CYCLES) begin
                            violation_code = VIOL_T_RRD;
                            violation_bank = proposed_bank;
                        end
                    end

                    COMMAND_READ,
                    COMMAND_WRITE: begin
                        if (!bank_active[proposed_bank]) begin
                            violation_code = VIOL_BANK_NOT_ACTIVE;
                            violation_bank = proposed_bank;
                        end else if (!bank_active_age_valid[proposed_bank] ||
                                     bank_active_age[proposed_bank] < TRCD_CYCLES) begin
                            violation_code = VIOL_T_RCD;
                            violation_bank = proposed_bank;
                        end
                    end

                    COMMAND_PRECHARGE: begin
                        if (proposed_address[10]) begin
                            for (comb_bank_index = 0;
                                 comb_bank_index < SDRAM_BANK_COUNT;
                                 comb_bank_index = comb_bank_index + 1) begin
                                if (violation_code == VIOL_NONE && bank_active[comb_bank_index]) begin
                                    if (!bank_active_age_valid[comb_bank_index] ||
                                        bank_active_age[comb_bank_index] < TRAS_MIN_CYCLES) begin
                                        violation_code = VIOL_T_RAS;
                                        violation_bank = comb_bank_index[1:0];
                                    end else if (bank_write_pending[comb_bank_index] ||
                                                 (bank_write_data_valid[comb_bank_index] &&
                                                  bank_write_data_age[comb_bank_index] < TWR_MANUAL_CYCLES)) begin
                                        violation_code = VIOL_T_WR;
                                        violation_bank = comb_bank_index[1:0];
                                    end else if (bank_read_age_valid[comb_bank_index] &&
                                                 bank_read_age[comb_bank_index] < TREAD_PRECHARGE_CYCLES) begin
                                        violation_code = VIOL_READ_PRECHARGE;
                                        violation_bank = comb_bank_index[1:0];
                                    end
                                end
                            end
                        end else begin
                            if (!bank_active[proposed_bank]) begin
                                violation_code = VIOL_BANK_NOT_ACTIVE;
                                violation_bank = proposed_bank;
                            end else if (!bank_active_age_valid[proposed_bank] ||
                                         bank_active_age[proposed_bank] < TRAS_MIN_CYCLES) begin
                                violation_code = VIOL_T_RAS;
                                violation_bank = proposed_bank;
                            end else if (bank_write_pending[proposed_bank] ||
                                         (bank_write_data_valid[proposed_bank] &&
                                          bank_write_data_age[proposed_bank] < TWR_MANUAL_CYCLES)) begin
                                violation_code = VIOL_T_WR;
                                violation_bank = proposed_bank;
                            end else if (bank_read_age_valid[proposed_bank] &&
                                         bank_read_age[proposed_bank] < TREAD_PRECHARGE_CYCLES) begin
                                violation_code = VIOL_READ_PRECHARGE;
                                violation_bank = proposed_bank;
                            end
                        end
                    end

                    COMMAND_AUTO_REFRESH: begin
                        for (comb_bank_index = 0;
                             comb_bank_index < SDRAM_BANK_COUNT;
                             comb_bank_index = comb_bank_index + 1) begin
                            if (violation_code == VIOL_NONE && bank_active[comb_bank_index]) begin
                                violation_code = VIOL_BANK_NOT_IDLE;
                                violation_bank = comb_bank_index[1:0];
                            end else if (violation_code == VIOL_NONE &&
                                         bank_precharge_age_valid[comb_bank_index] &&
                                         bank_precharge_age[comb_bank_index] < TRP_CYCLES) begin
                                violation_code = VIOL_T_RP;
                                violation_bank = comb_bank_index[1:0];
                            end
                        end
                    end

                    COMMAND_LOAD_MODE: begin
                        for (comb_bank_index = 0;
                             comb_bank_index < SDRAM_BANK_COUNT;
                             comb_bank_index = comb_bank_index + 1) begin
                            if (violation_code == VIOL_NONE && bank_active[comb_bank_index]) begin
                                violation_code = VIOL_BANK_NOT_IDLE;
                                violation_bank = comb_bank_index[1:0];
                            end else if (violation_code == VIOL_NONE &&
                                         bank_precharge_age_valid[comb_bank_index] &&
                                         bank_precharge_age[comb_bank_index] < TRP_CYCLES) begin
                                violation_code = VIOL_T_RP;
                                violation_bank = comb_bank_index[1:0];
                            end
                        end
                    end

                    COMMAND_NOP,
                    COMMAND_INHIBIT,
                    COMMAND_BURST_TERM: begin
                        violation_code = VIOL_NONE;
                    end

                    default:
                        violation_code = VIOL_INVALID_COMMAND;
                endcase
            end

            timing_violation = (violation_code != VIOL_NONE);
            command_allowed = (violation_code == VIOL_NONE);
        end
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            for (sequential_bank_index = 0; sequential_bank_index < SDRAM_BANK_COUNT; sequential_bank_index = sequential_bank_index + 1) begin
                bank_active[sequential_bank_index] <= 1'b0;
                bank_active_age[sequential_bank_index] <= 8'd0;
                bank_active_age_valid[sequential_bank_index] <= 1'b0;
                bank_tras_max_age[sequential_bank_index] <= '0;
                bank_precharge_age[sequential_bank_index] <= 8'd0;
                bank_precharge_age_valid[sequential_bank_index] <= 1'b0;
                bank_read_age[sequential_bank_index] <= 8'd0;
                bank_read_age_valid[sequential_bank_index] <= 1'b0;
                bank_write_age[sequential_bank_index] <= 8'd0;
                bank_write_age_valid[sequential_bank_index] <= 1'b0;
                bank_write_data_age[sequential_bank_index] <= 8'd0;
                bank_write_data_valid[sequential_bank_index] <= 1'b0;
                bank_write_pending[sequential_bank_index] <= 1'b0;
            end

            global_active_age <= 8'd0;
            global_active_age_valid <= 1'b0;
            global_active_bank <= '0;
            global_refresh_age <= 8'd0;
            global_refresh_age_valid <= 1'b0;
            global_mrd_age <= 8'd0;
            global_mrd_age_valid <= 1'b0;
            refresh_deadline_age <= 10'd0;
        end else begin
            for (sequential_bank_index = 0; sequential_bank_index < SDRAM_BANK_COUNT; sequential_bank_index = sequential_bank_index + 1) begin
                if (bank_active_age_valid[sequential_bank_index] &&
                    bank_active_age[sequential_bank_index] != AGE_SATURATION)
                    bank_active_age[sequential_bank_index] <= bank_active_age[sequential_bank_index] + 8'd1;

                if (bank_active[sequential_bank_index] &&
                    bank_tras_max_age[sequential_bank_index] != TRAS_MAX_AGE_SATURATION)
                    bank_tras_max_age[sequential_bank_index] <= bank_tras_max_age[sequential_bank_index] + 1'b1;

                if (bank_precharge_age_valid[sequential_bank_index] &&
                    bank_precharge_age[sequential_bank_index] != AGE_SATURATION)
                    bank_precharge_age[sequential_bank_index] <= bank_precharge_age[sequential_bank_index] + 8'd1;

                if (bank_read_age_valid[sequential_bank_index] &&
                    bank_read_age[sequential_bank_index] != AGE_SATURATION)
                    bank_read_age[sequential_bank_index] <= bank_read_age[sequential_bank_index] + 8'd1;

                if (bank_write_age_valid[sequential_bank_index] &&
                    bank_write_age[sequential_bank_index] != AGE_SATURATION)
                    bank_write_age[sequential_bank_index] <= bank_write_age[sequential_bank_index] + 8'd1;

                if (bank_write_data_valid[sequential_bank_index] &&
                    bank_write_data_age[sequential_bank_index] != AGE_SATURATION)
                    bank_write_data_age[sequential_bank_index] <= bank_write_data_age[sequential_bank_index] + 8'd1;
            end

            if (global_active_age_valid && global_active_age != AGE_SATURATION)
                global_active_age <= global_active_age + 8'd1;
            if (global_refresh_age_valid && global_refresh_age != AGE_SATURATION)
                global_refresh_age <= global_refresh_age + 8'd1;
            if (global_mrd_age_valid && global_mrd_age != AGE_SATURATION)
                global_mrd_age <= global_mrd_age + 8'd1;

            // Start the normal-operation refresh interval only after initialization.
            // PRECHARGE and AUTO REFRESH remain legal when refresh becomes due so
            // the controller can close banks and service the refresh deadline.
            if (!initialization_done)
                refresh_deadline_age <= 10'd0;
            else if (refresh_deadline_age != 10'd1023)
                refresh_deadline_age <= refresh_deadline_age + 10'd1;

            if (command_accepted) begin
                case (accepted_command)
                    COMMAND_ACTIVE: begin
                        bank_active[accepted_bank] <= 1'b1;
                        bank_active_age[accepted_bank] <= 8'd0;
                        bank_active_age_valid[accepted_bank] <= 1'b1;
                        bank_tras_max_age[accepted_bank] <= '0;
                        bank_precharge_age_valid[accepted_bank] <= 1'b0;
                        bank_read_age_valid[accepted_bank] <= 1'b0;
                        bank_write_age_valid[accepted_bank] <= 1'b0;
                        bank_write_data_valid[accepted_bank] <= 1'b0;
                        bank_write_pending[accepted_bank] <= 1'b0;
                        global_active_age <= 8'd0;
                        global_active_age_valid <= 1'b1;
                        global_active_bank <= accepted_bank;
                    end

                    COMMAND_READ: begin
                        bank_read_age[accepted_bank] <= 8'd0;
                        bank_read_age_valid[accepted_bank] <= 1'b1;
                    end

                    COMMAND_WRITE: begin
                        bank_write_age[accepted_bank] <= 8'd0;
                        bank_write_age_valid[accepted_bank] <= 1'b1;
                        bank_write_pending[accepted_bank] <= 1'b1;
                        bank_write_data_valid[accepted_bank] <= 1'b0;
                        bank_write_data_age[accepted_bank] <= 8'd0;
                    end

                    COMMAND_PRECHARGE: begin
                        if (accepted_address[10]) begin
                               for (sequential_bank_index = 0;
                                   sequential_bank_index < SDRAM_BANK_COUNT;
                                   sequential_bank_index = sequential_bank_index + 1) begin
                                  bank_active[sequential_bank_index] <= 1'b0;
                                  bank_tras_max_age[sequential_bank_index] <= '0;
                                  bank_precharge_age[sequential_bank_index] <= 8'd0;
                                  bank_precharge_age_valid[sequential_bank_index] <= 1'b1;
                                  bank_read_age_valid[sequential_bank_index] <= 1'b0;
                                  bank_write_age_valid[sequential_bank_index] <= 1'b0;
                                  bank_write_data_valid[sequential_bank_index] <= 1'b0;
                                  bank_write_pending[sequential_bank_index] <= 1'b0;
                            end
                        end else begin
                            bank_active[accepted_bank] <= 1'b0;
                            bank_tras_max_age[accepted_bank] <= '0;
                            bank_precharge_age[accepted_bank] <= 8'd0;
                            bank_precharge_age_valid[accepted_bank] <= 1'b1;
                            bank_read_age_valid[accepted_bank] <= 1'b0;
                            bank_write_age_valid[accepted_bank] <= 1'b0;
                            bank_write_data_valid[accepted_bank] <= 1'b0;
                            bank_write_pending[accepted_bank] <= 1'b0;
                        end
                    end

                    COMMAND_AUTO_REFRESH: begin
                        global_refresh_age <= 8'd0;
                        global_refresh_age_valid <= 1'b1;
                        refresh_deadline_age <= 10'd0;
                            for (sequential_bank_index = 0;
                                sequential_bank_index < SDRAM_BANK_COUNT;
                                sequential_bank_index = sequential_bank_index + 1) begin
                               bank_active[sequential_bank_index] <= 1'b0;
                               bank_tras_max_age[sequential_bank_index] <= '0;
                               bank_precharge_age[sequential_bank_index] <= 8'd0;
                               bank_precharge_age_valid[sequential_bank_index] <= 1'b1;
                               bank_read_age_valid[sequential_bank_index] <= 1'b0;
                               bank_write_age_valid[sequential_bank_index] <= 1'b0;
                               bank_write_data_valid[sequential_bank_index] <= 1'b0;
                               bank_write_pending[sequential_bank_index] <= 1'b0;
                        end
                    end

                    COMMAND_LOAD_MODE: begin
                        global_mrd_age <= 8'd0;
                        global_mrd_age_valid <= 1'b1;
                    end

                    default: begin
                    end
                endcase
            end

            if (write_burst_complete) begin
                bank_write_pending[write_burst_bank] <= 1'b0;
                bank_write_data_valid[write_burst_bank] <= 1'b1;
                bank_write_data_age[write_burst_bank] <= 8'd0;
            end
        end
    end

endmodule
