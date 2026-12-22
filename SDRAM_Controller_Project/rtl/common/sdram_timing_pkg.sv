`timescale 1ns/1ps

package sdram_timing_pkg;

    // Section A: Clock configuration
    // 100 MHz is the project target; it is separate from verified datasheet timing.
    localparam int unsigned TARGET_CLOCK_FREQUENCY_HZ = 100_000_000;
    // Target clock period in picoseconds.
    localparam int unsigned TARGET_CLOCK_PERIOD_PS = 10_000;

    // Section B: Timing parameter definitions
    // Timing values remain absent until checked against the exact datasheet
    // speed grade and operating conditions.
    typedef enum logic {
        TIMING_PENDING   = 1'b0,
        TIMING_VERIFIED  = 1'b1
    } timing_status_t;

    // Values extracted from the supplied timing document are represented as
    // project candidates, not as original-datasheet-verified facts.
    localparam int unsigned TRCD_CYCLES = 2;
    localparam int unsigned TRP_CYCLES = 2;
    localparam int unsigned TRAS_MIN_CYCLES = 5;
    localparam int unsigned TRAS_MIN_NS = 44;
    localparam int unsigned TRAS_MAX_US = 120;
    localparam int unsigned TRC_CYCLES = 7;
    localparam int unsigned TRFC_CYCLES = 7;
    localparam int unsigned TRRD_CYCLES = 2;
    localparam int unsigned TWR_MANUAL_CYCLES = 2;
    localparam int unsigned TWR_MANUAL_NS = 15;
    // Candidate value only; project approval and reconciliation with Phase 2 remain pending.
    localparam int unsigned TMRD_CYCLES = 2;
    localparam int unsigned TREFI_CYCLES = 781;
    localparam int unsigned TRAS_MAX_NS = 120_000;
    localparam int unsigned POWERUP_DELAY_CYCLES = 10_000;
    // Candidate derived from the local Micron Figure 26 audit; project approval remains pending.
    localparam int unsigned TREAD_PRECHARGE_CYCLES = 4;
    localparam int unsigned REFRESH_ROW_COUNT = 8192;
    localparam int unsigned REFRESH_WINDOW_MS = 64;
    localparam int unsigned TREFI_PS = 7812500;

    // All extracted values remain pending until the original manufacturer
    // datasheet's AC tables and applicable footnotes are inspected.
    localparam timing_status_t TRCD_STATUS = TIMING_PENDING;
    localparam timing_status_t TRP_STATUS = TIMING_PENDING;
    localparam timing_status_t TRAS_STATUS = TIMING_PENDING;
    localparam timing_status_t TRC_STATUS = TIMING_PENDING;
    localparam timing_status_t TRFC_STATUS = TIMING_PENDING;
    localparam timing_status_t TRRD_STATUS = TIMING_PENDING;
    localparam timing_status_t TWR_STATUS = TIMING_PENDING;
    localparam timing_status_t TMRD_STATUS = TIMING_PENDING;
    localparam timing_status_t TREFI_STATUS = TIMING_PENDING;
    localparam timing_status_t TREAD_PRECHARGE_STATUS = TIMING_PENDING;
    // tRTP has no separately named minimum in the supplied document.
    localparam timing_status_t TRTP_STATUS = TIMING_PENDING;

    // Exact timing-rule violation codes for the timing legality controller.
    typedef enum logic [4:0] {
        VIOL_NONE                 = 5'd0,
        VIOL_NOT_INITIALIZED      = 5'd1,
        VIOL_T_RCD                = 5'd2,
        VIOL_T_RP                 = 5'd3,
        VIOL_T_RAS                = 5'd4,
        VIOL_T_RC                 = 5'd5,
        VIOL_T_RRD                = 5'd6,
        VIOL_T_RFC                = 5'd7,
        VIOL_T_MRD                = 5'd8,
        VIOL_T_WR                 = 5'd9,
        VIOL_T_REF                = 5'd10,
        VIOL_BANK_NOT_ACTIVE      = 5'd11,
        VIOL_BANK_ALREADY_ACTIVE  = 5'd12,
        VIOL_BANK_NOT_IDLE        = 5'd13,
        VIOL_READ_PRECHARGE       = 5'd14,
        VIOL_INVALID_COMMAND      = 5'd15
    } timing_violation_t;

    // Section C: Timing conversion
    // Future code shall use:
    // required_cycles = CEILING(required_time_ps / TARGET_CLOCK_PERIOD_PS).
    // Rounding up prevents a minimum timing constraint from being violated
    // when it is not an exact multiple of the clock period.

endpackage
