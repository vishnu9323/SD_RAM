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
    localparam int unsigned TMRD_CYCLES = 3;
    localparam int unsigned TREFI_CYCLES = 781;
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
    // tRTP has no separately named minimum in the supplied document.
    localparam timing_status_t TRTP_STATUS = TIMING_PENDING;

    // Section C: Timing conversion
    // Future code shall use:
    // required_cycles = CEILING(required_time_ps / TARGET_CLOCK_PERIOD_PS).
    // Rounding up prevents a minimum timing constraint from being violated
    // when it is not an exact multiple of the clock period.

endpackage
