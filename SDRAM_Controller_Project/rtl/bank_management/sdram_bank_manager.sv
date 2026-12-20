`timescale 1ns/1ps

import sdram_pkg::*;

module sdram_bank_manager (
    input  logic                               clk,
    input  logic                               reset_n,
    input  logic                               request_valid,
    input  logic [SDRAM_BANK_ADDR_WIDTH-1:0]   request_bank,
    input  logic [SDRAM_ROW_ADDR_WIDTH-1:0]    request_row,
    input  logic                               command_accepted,
    input  sdram_command_t                     accepted_command,
    input  logic [SDRAM_BANK_ADDR_WIDTH-1:0]   accepted_bank,
    input  logic [SDRAM_ADDR_PIN_WIDTH-1:0]    accepted_address,
    output logic                               request_result_valid,
    output bank_request_result_t              request_result,
    output bank_state_t                        selected_bank_state,
    output logic [SDRAM_ROW_ADDR_WIDTH-1:0]    selected_open_row,
    output logic                               selected_bank_active,
    output logic [SDRAM_BANK_COUNT-1:0]        bank_active_vector,
    output logic [SDRAM_BANK_COUNT*SDRAM_ROW_ADDR_WIDTH-1:0] bank_open_rows
);

    bank_state_t bank_state [0:SDRAM_BANK_COUNT-1];
    logic [SDRAM_ROW_ADDR_WIDTH-1:0] open_row [0:SDRAM_BANK_COUNT-1];
    integer bank_index;

    always_comb begin
        request_result_valid = request_valid;
        request_result = BANK_CLASS_IDLE;
        selected_bank_state = BANK_IDLE;
        selected_open_row = '0;
        selected_bank_active = 1'b0;
        bank_active_vector = '0;
        bank_open_rows = '0;

        for (int unsigned index = 0; index < SDRAM_BANK_COUNT; index++) begin
            bank_active_vector[index] = (bank_state[index] == BANK_ACTIVE);
            bank_open_rows[
                index * SDRAM_ROW_ADDR_WIDTH +: SDRAM_ROW_ADDR_WIDTH
            ] = open_row[index];
        end

        if (request_valid) begin
            selected_bank_state = bank_state[request_bank];
            selected_open_row = open_row[request_bank];
            selected_bank_active = (bank_state[request_bank] == BANK_ACTIVE);

            if (bank_state[request_bank] == BANK_IDLE)
                request_result = BANK_CLASS_IDLE;
            else if (open_row[request_bank] == request_row)
                request_result = BANK_CLASS_ROW_HIT;
            else
                request_result = BANK_CLASS_ROW_CONFLICT;
        end
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            for (bank_index = 0; bank_index < SDRAM_BANK_COUNT; bank_index++) begin
                bank_state[bank_index] <= BANK_IDLE;
                open_row[bank_index] <= '0;
            end
        end else if (command_accepted) begin
            case (accepted_command)
                COMMAND_ACTIVE: begin
                    bank_state[accepted_bank] <= BANK_ACTIVE;
                    open_row[accepted_bank] <= accepted_address[
                        SDRAM_ROW_ADDR_WIDTH-1:0
                    ];
                end

                COMMAND_PRECHARGE: begin
                    if (accepted_address[10]) begin
                        for (bank_index = 0; bank_index < SDRAM_BANK_COUNT; bank_index++) begin
                            bank_state[bank_index] <= BANK_IDLE;
                            open_row[bank_index] <= '0;
                        end
                    end else begin
                        bank_state[accepted_bank] <= BANK_IDLE;
                        open_row[accepted_bank] <= '0;
                    end
                end

                default: begin
                    // Other accepted commands do not change bank tracking state.
                end
            endcase
        end
    end

endmodule
