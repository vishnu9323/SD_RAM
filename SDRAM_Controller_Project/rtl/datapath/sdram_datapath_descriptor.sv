`timescale 1ns/1ps

import sdram_pkg::*;

// Phase 7.1.1/7.1.2 logical descriptor slot.
// This module reserves and stores one host descriptor. It does not issue a
// column command, drive SDRAM DQ, or implement a data beat counter.
module sdram_datapath_descriptor (
    input  logic                             clk,
    input  logic                             reset_n,

    input  logic                             dp_desc_valid,
    output logic                             dp_desc_ready,
    input  logic                             dp_desc_write,
    input  logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_desc_bank,
    input  logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] dp_desc_column,
    input  logic [HOST_WRITE_DATA_WIDTH-1:0] dp_desc_write_data,
    input  logic [HOST_WRITE_STROBE_WIDTH-1:0] dp_desc_write_strobe,

    output logic                             dp_busy,
    output logic                             dp_stored_write,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_stored_bank,
    output logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] dp_stored_column,
    output logic [HOST_WRITE_DATA_WIDTH-1:0] dp_stored_write_data,
    output logic [HOST_WRITE_STROBE_WIDTH-1:0] dp_stored_write_strobe,

    input  logic                             dp_cancel,
    input  logic                             dp_column_fire,
    output logic                             dp_cancel_accepted,
    output logic                             dp_cancel_rejected,
    input  logic                             release_valid
);

    logic busy_reg;
    logic stored_write;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] stored_bank;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] stored_column;
    logic [HOST_WRITE_DATA_WIDTH-1:0] stored_write_data;
    logic [HOST_WRITE_STROBE_WIDTH-1:0] stored_write_strobe;
    logic column_fire_seen;

    assign dp_desc_ready = !busy_reg;
    assign dp_busy = busy_reg;
    assign dp_stored_write = stored_write;
    assign dp_stored_bank = stored_bank;
    assign dp_stored_column = stored_column;
    assign dp_stored_write_data = stored_write_data;
    assign dp_stored_write_strobe = stored_write_strobe;
    assign dp_cancel_accepted = busy_reg && !column_fire_seen && dp_cancel &&
                                !dp_column_fire;
    assign dp_cancel_rejected = busy_reg &&
                                (column_fire_seen || dp_column_fire) &&
                                dp_cancel;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            busy_reg <= 1'b0;
            stored_write <= 1'b0;
            stored_bank <= '0;
            stored_column <= '0;
            stored_write_data <= '0;
            stored_write_strobe <= '0;
            column_fire_seen <= 1'b0;
        end else begin
            if (dp_cancel_accepted) begin
                busy_reg <= 1'b0;
                stored_write <= 1'b0;
                stored_bank <= '0;
                stored_column <= '0;
                stored_write_data <= '0;
                stored_write_strobe <= '0;
                column_fire_seen <= 1'b0;
            end else if (release_valid && busy_reg) begin
                busy_reg <= 1'b0;
                stored_write <= 1'b0;
                stored_bank <= '0;
                stored_column <= '0;
                stored_write_data <= '0;
                stored_write_strobe <= '0;
                column_fire_seen <= 1'b0;
            end else if (dp_column_fire && busy_reg) begin
                column_fire_seen <= 1'b1;
            end else if (dp_desc_valid && dp_desc_ready) begin
                busy_reg <= 1'b1;
                stored_write <= dp_desc_write;
                stored_bank <= dp_desc_bank;
                stored_column <= dp_desc_column;
                stored_write_data <= dp_desc_write_data;
                stored_write_strobe <= dp_desc_write_strobe;
                column_fire_seen <= 1'b0;
            end
        end
    end

endmodule
