`timescale 1ns/1ps

// Generates the scheduler's three command-class grants. Phase 5 timing
// legality remains a separate scheduler-internal gate.
module sdram_command_approval_policy (
    input  logic       reset_n,
    input  logic       initialization_done,
    input  logic [3:0] scheduler_state,
    output logic       host_timing_approved,
    output logic       refresh_timing_approved,
    output logic       maintenance_timing_approved
);

    localparam logic [3:0] SCH_ARBITRATE          = 4'd0;
    localparam logic [3:0] SCH_COMMAND_PRESENT    = 4'd1;
    localparam logic [3:0] SCH_HOST_CLASSIFY      = 4'd2;
    localparam logic [3:0] SCH_HOST_RESPONSE      = 4'd8;
    localparam logic [3:0] SCH_REFRESH_PRE_QUERY  = 4'd9;
    localparam logic [3:0] SCH_REFRESH_BANK_SCAN  = 4'd10;
    localparam logic [3:0] SCH_REFRESH_AUTO_QUERY = 4'd12;
    localparam logic [3:0] SCH_TRAS_PRE_QUERY     = 4'd14;

    // Continuous decodes keep the class grants purely combinational and
    // avoid simulator-dependent re-entry through scheduler-facing outputs.
    assign host_timing_approved = reset_n && initialization_done &&
        ((scheduler_state == SCH_ARBITRATE) ||
         (scheduler_state == SCH_HOST_CLASSIFY) ||
         (scheduler_state == 4'd3) || (scheduler_state == 4'd4) ||
         (scheduler_state == 4'd5) || (scheduler_state == 4'd6) ||
         (scheduler_state == 4'd7) ||
         (scheduler_state == SCH_HOST_RESPONSE));

    assign refresh_timing_approved = reset_n && initialization_done &&
        (scheduler_state == SCH_REFRESH_AUTO_QUERY);

    assign maintenance_timing_approved = reset_n && initialization_done &&
        ((scheduler_state == SCH_REFRESH_PRE_QUERY) ||
         (scheduler_state == SCH_REFRESH_BANK_SCAN) ||
         (scheduler_state == SCH_TRAS_PRE_QUERY));

endmodule
