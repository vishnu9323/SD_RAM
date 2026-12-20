`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

module sdram_init #(
    parameter int unsigned POWERUP_DELAY_CYCLES = 10000,
    parameter int unsigned TRP_WAIT_CYCLES      = sdram_timing_pkg::TRP_CYCLES,
    parameter int unsigned TRFC_WAIT_CYCLES     = sdram_timing_pkg::TRFC_CYCLES,
    parameter int unsigned TMRD_WAIT_CYCLES     = sdram_timing_pkg::TMRD_CYCLES
) (
    input  logic             clk,
    input  logic             reset_n,
    input  logic             init_start,
    input  logic             cmd_ready,
    output logic             cke,
    output logic             cmd_valid,
    output sdram_command_t   cmd,
    output logic [12:0]      cmd_addr,
    output logic [1:0]       cmd_ba,
    output logic             init_busy,
    output logic             init_done
);

    typedef enum logic [3:0] {
        INIT_IDLE             = 4'd0,
        INIT_POWERUP_WAIT     = 4'd1,
        INIT_PRECHARGE_ALL    = 4'd2,
        INIT_WAIT_TRP         = 4'd3,
        INIT_AUTO_REFRESH_1   = 4'd4,
        INIT_WAIT_TRFC_1      = 4'd5,
        INIT_AUTO_REFRESH_2   = 4'd6,
        INIT_WAIT_TRFC_2      = 4'd7,
        INIT_LOAD_MODE_REG    = 4'd8,
        INIT_WAIT_TMRD        = 4'd9,
        INIT_COMPLETE         = 4'd10
    } init_state_t;

    init_state_t state;
    init_state_t state_next;

    logic [31:0] wait_counter;
    logic [31:0] wait_limit;
    logic        wait_complete;

    always_comb begin
        state_next = state;
        wait_complete = 1'b0;
        wait_limit = 32'd0;

        if (state == INIT_POWERUP_WAIT)
            wait_limit = POWERUP_DELAY_CYCLES;
        else if (state == INIT_WAIT_TRP)
            wait_limit = TRP_WAIT_CYCLES;
        else if (state == INIT_WAIT_TRFC_1 || state == INIT_WAIT_TRFC_2)
            wait_limit = TRFC_WAIT_CYCLES;
        else if (state == INIT_WAIT_TMRD)
            wait_limit = TMRD_WAIT_CYCLES;

        if (wait_limit != 32'd0 && wait_counter <= 32'd1)
            wait_complete = 1'b1;

        case (state)
            INIT_IDLE:
                if (init_start)
                    state_next = INIT_POWERUP_WAIT;

            INIT_POWERUP_WAIT:
                if (wait_complete)
                    state_next = INIT_PRECHARGE_ALL;

            INIT_PRECHARGE_ALL:
                if (cmd_valid && cmd_ready)
                    state_next = INIT_WAIT_TRP;

            INIT_WAIT_TRP:
                if (wait_complete)
                    state_next = INIT_AUTO_REFRESH_1;

            INIT_AUTO_REFRESH_1:
                if (cmd_valid && cmd_ready)
                    state_next = INIT_WAIT_TRFC_1;

            INIT_WAIT_TRFC_1:
                if (wait_complete)
                    state_next = INIT_AUTO_REFRESH_2;

            INIT_AUTO_REFRESH_2:
                if (cmd_valid && cmd_ready)
                    state_next = INIT_WAIT_TRFC_2;

            INIT_WAIT_TRFC_2:
                if (wait_complete)
                    state_next = INIT_LOAD_MODE_REG;

            INIT_LOAD_MODE_REG:
                if (cmd_valid && cmd_ready)
                    state_next = INIT_WAIT_TMRD;

            INIT_WAIT_TMRD:
                if (wait_complete)
                    state_next = INIT_COMPLETE;

            INIT_COMPLETE:
                state_next = INIT_COMPLETE;

            default:
                state_next = INIT_IDLE;
        endcase
    end

    always_comb begin
        cke = 1'b0;
        cmd_valid = 1'b0;
        cmd = COMMAND_INHIBIT;
        cmd_addr = 13'd0;
        cmd_ba = 2'd0;
        init_busy = 1'b0;
        init_done = 1'b0;

        case (state)
            INIT_IDLE: begin
                cke = 1'b0;
            end

            INIT_POWERUP_WAIT: begin
                cke = 1'b1;
                init_busy = 1'b1;
            end

            INIT_PRECHARGE_ALL: begin
                cke = 1'b1;
                init_busy = 1'b1;
                cmd_valid = 1'b1;
                cmd = COMMAND_PRECHARGE;
                cmd_addr = 13'h0400;
                cmd_ba = 2'b00;
            end

            INIT_WAIT_TRP: begin
                cke = 1'b1;
                init_busy = 1'b1;
            end

            INIT_AUTO_REFRESH_1: begin
                cke = 1'b1;
                init_busy = 1'b1;
                cmd_valid = 1'b1;
                cmd = COMMAND_AUTO_REFRESH;
            end

            INIT_WAIT_TRFC_1: begin
                cke = 1'b1;
                init_busy = 1'b1;
            end

            INIT_AUTO_REFRESH_2: begin
                cke = 1'b1;
                init_busy = 1'b1;
                cmd_valid = 1'b1;
                cmd = COMMAND_AUTO_REFRESH;
            end

            INIT_WAIT_TRFC_2: begin
                cke = 1'b1;
                init_busy = 1'b1;
            end

            INIT_LOAD_MODE_REG: begin
                cke = 1'b1;
                init_busy = 1'b1;
                cmd_valid = 1'b1;
                cmd = COMMAND_LOAD_MODE;
                cmd_addr = MODE_REGISTER_BL4_CL2;
                cmd_ba = 2'b00;
            end

            INIT_WAIT_TMRD: begin
                cke = 1'b1;
                init_busy = 1'b1;
            end

            INIT_COMPLETE: begin
                cke = 1'b1;
                init_busy = 1'b0;
                init_done = 1'b1;
            end

            default: begin
                cke = 1'b0;
            end
        endcase
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state <= INIT_IDLE;
            wait_counter <= 32'd0;
        end else begin
            state <= state_next;

            if (state != state_next) begin
                if (state_next == INIT_POWERUP_WAIT)
                    wait_counter <= POWERUP_DELAY_CYCLES - 32'd1;
                else if (state_next == INIT_WAIT_TRP)
                    wait_counter <= TRP_WAIT_CYCLES - 32'd1;
                else if (state_next == INIT_WAIT_TRFC_1 ||
                         state_next == INIT_WAIT_TRFC_2)
                    wait_counter <= TRFC_WAIT_CYCLES - 32'd1;
                else if (state_next == INIT_WAIT_TMRD)
                    wait_counter <= TMRD_WAIT_CYCLES - 32'd1;
                else
                    wait_counter <= 32'd0;
            end else if (wait_limit != 32'd0) begin
                if (wait_counter != 32'd0)
                    wait_counter <= wait_counter - 32'd1;
            end
        end
    end

endmodule








