`timescale 1ns/1ps

import sdram_pkg::*;

module sdram_address_decoder (
    input  logic                              address_valid,
    input  logic [HOST_ADDRESS_WIDTH-1:0]     logical_address,
    output logic                              decode_valid,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0]  bank_address,
    output logic [SDRAM_ROW_ADDR_WIDTH-1:0]   row_address,
    output logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] column_address
);

    localparam int unsigned COLUMN_LSB = 0;
    localparam int unsigned ROW_LSB = COLUMN_LSB + SDRAM_COLUMN_ADDR_WIDTH;
    localparam int unsigned BANK_LSB = ROW_LSB + SDRAM_ROW_ADDR_WIDTH;

    assign decode_valid = address_valid;
    assign bank_address = address_valid
        ? logical_address[BANK_LSB + SDRAM_BANK_ADDR_WIDTH - 1 : BANK_LSB]
        : '0;
    assign row_address = address_valid
        ? logical_address[ROW_LSB + SDRAM_ROW_ADDR_WIDTH - 1 : ROW_LSB]
        : '0;
    assign column_address = address_valid
        ? logical_address[COLUMN_LSB + SDRAM_COLUMN_ADDR_WIDTH - 1 : COLUMN_LSB]
        : '0;

endmodule
