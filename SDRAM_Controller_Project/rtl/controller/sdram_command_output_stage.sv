`timescale 1ns/1ps

import sdram_pkg::*;

// Zero-pipeline SDR SDRAM pin mapper. The SDRAM has no command-ready pin;
// the stage is ready when reset is released, CKE is active, and the command
// enum is valid. Scheduler acceptance and physical issue share one clock edge.
module sdram_command_output_stage (
    input  logic                             clk,
    input  logic                             reset_n,
    input  logic                             cke_in,
    input  logic                             cmd_valid,
    output logic                             cmd_ready,
    input  logic [3:0]                       cmd_command,
    input  logic [SDRAM_BANK_ADDR_WIDTH-1:0] cmd_bank,
    input  logic [SDRAM_ADDR_PIN_WIDTH-1:0]  cmd_address,
    input  logic [1:0]                       dqm_in,

    output logic                             cmd_accepted,
    output logic                             sdram_clk,
    output logic                             sdram_cke,
    output logic                             sdram_cs_n,
    output logic                             sdram_ras_n,
    output logic                             sdram_cas_n,
    output logic                             sdram_we_n,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0] sdram_ba,
    output logic [SDRAM_ADDR_PIN_WIDTH-1:0]  sdram_a,
    output logic [1:0]                       sdram_dqm
);

    logic command_encoding_valid;
    logic [3:0] physical_command;

    function automatic logic is_valid_command(input logic [3:0] command_code);
        begin
            case (command_code)
                COMMAND_INHIBIT,
                COMMAND_NOP,
                COMMAND_ACTIVE,
                COMMAND_READ,
                COMMAND_WRITE,
                COMMAND_BURST_TERM,
                COMMAND_PRECHARGE,
                COMMAND_AUTO_REFRESH,
                COMMAND_LOAD_MODE: is_valid_command = 1'b1;
                default: is_valid_command = 1'b0;
            endcase
        end
    endfunction

    assign command_encoding_valid = is_valid_command(cmd_command);
    assign physical_command = (!reset_n || !cke_in ||
                               (cmd_valid && !command_encoding_valid))
                                  ? COMMAND_INHIBIT
                                  : (cmd_valid ? cmd_command : COMMAND_NOP);

    assign sdram_clk = clk;
    assign sdram_cke = reset_n && cke_in;
    assign cmd_ready = reset_n && cke_in && command_encoding_valid;
    assign cmd_accepted = cmd_valid && cmd_ready;

    assign sdram_ba = (reset_n && cke_in && cmd_valid && command_encoding_valid)
                          ? cmd_bank : '0;
    assign sdram_a = (reset_n && cke_in && cmd_valid && command_encoding_valid)
                         ? cmd_address : '0;
    assign sdram_dqm = (reset_n && cke_in) ? dqm_in : 2'b11;
    assign sdram_cs_n = physical_command[3];
    assign sdram_ras_n = physical_command[2];
    assign sdram_cas_n = physical_command[1];
    assign sdram_we_n = physical_command[0];

endmodule
