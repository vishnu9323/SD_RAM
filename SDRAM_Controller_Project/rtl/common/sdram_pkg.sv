`timescale 1ns/1ps

package sdram_pkg;

    // Section A: Device configuration
    // Data width of the 16-bit SDRAM data bus.
    localparam int unsigned SDRAM_DATA_WIDTH = 16;
    // Number of independently selectable SDRAM banks.
    localparam int unsigned SDRAM_BANK_COUNT = 4;
    // Width of the bank address pins and physical bank address field.
    localparam int unsigned SDRAM_BANK_ADDR_WIDTH = 2;
    // Width of the row address presented on the A[12:0] pins.
    localparam int unsigned SDRAM_ROW_ADDR_WIDTH = 13;
    // Width of the column address for the x16 device.
    localparam int unsigned SDRAM_COLUMN_ADDR_WIDTH = 9;
    // Rows available in each bank.
    localparam int unsigned SDRAM_ROWS_PER_BANK = 8192;
    // Columns available in each bank row.
    localparam int unsigned SDRAM_COLUMNS_PER_ROW = 512;
    // Width of the physical address-pin bus.
    localparam int unsigned SDRAM_ADDR_PIN_WIDTH = 13;
    // Width of the byte/word data-mask bus.
    localparam int unsigned SDRAM_DQM_WIDTH = 2;
    // Project-approved programmed burst length.
    localparam int unsigned SDRAM_BURST_LENGTH = 4;
    // Project-approved CAS latency.
    localparam int unsigned SDRAM_CAS_LATENCY = 2;
    // Burst type is sequential in the approved project configuration.
    localparam logic SDRAM_BURST_TYPE_SEQUENTIAL = 1'b0;
    // Fixed BL4 host payload widths.
    localparam int unsigned HOST_WRITE_DATA_WIDTH = 64;
    localparam int unsigned HOST_WRITE_STROBE_WIDTH = 8;
    localparam int unsigned HOST_READ_DATA_WIDTH = 64;

    // Micron Rev. W datasheet, Figure 19, page 47:
    // BL4, sequential, CAS latency 2, standard mode, and programmed write burst.
    localparam logic [12:0] MODE_REGISTER_BL4_CL2 = 13'h022;
    localparam logic [12:0] MODE_REGISTER_BL4_CL2_PENDING = MODE_REGISTER_BL4_CL2;
    localparam logic [2:0] MODE_REGISTER_BURST_LENGTH_FIELD = 3'b010;
    localparam logic MODE_REGISTER_BURST_TYPE_FIELD = 1'b0;
    localparam logic [2:0] MODE_REGISTER_CAS_LATENCY_FIELD = 3'b010;
    localparam logic [1:0] MODE_REGISTER_OPERATING_MODE_FIELD = 2'b00;
    localparam logic MODE_REGISTER_WRITE_BURST_FIELD = 1'b0;

    // Section B: SDRAM command encoding
    // The enum stores {CS_N, RAS_N, CAS_N, WE_N}. All command values use
    // the four active-low physical control-pin encoding from SDR SDRAM.
    typedef enum logic [3:0] {
        COMMAND_INHIBIT       = 4'b1111,
        COMMAND_NOP           = 4'b0111,
        COMMAND_ACTIVE        = 4'b0011,
        COMMAND_READ          = 4'b0101,
        COMMAND_WRITE         = 4'b0100,
        COMMAND_BURST_TERM    = 4'b0110,
        COMMAND_PRECHARGE     = 4'b0010,
        COMMAND_AUTO_REFRESH  = 4'b0001,
        COMMAND_LOAD_MODE     = 4'b0000
    } sdram_command_t;

    // Section C: Minimal bank state
    // Future bank-management logic will use these states. No bank FSM is implemented here.
    typedef enum logic [0:0] {
        BANK_IDLE   = 1'b0,
        BANK_ACTIVE = 1'b1
    } bank_state_t;

    // Classification of a requested bank/row against the current bank record.
    // Distinct names avoid colliding with BANK_IDLE in bank_state_t.
    typedef enum logic [1:0] {
        BANK_CLASS_IDLE       = 2'b00,
        BANK_CLASS_ROW_HIT    = 2'b01,
        BANK_CLASS_ROW_CONFLICT = 2'b10
    } bank_request_result_t;

    // Section D: Shared controller state
    // Future scheduler/frontend modules may use these states to distinguish idle
    // and busy controller operation. This package does not implement an FSM.
    typedef enum logic [0:0] {
        CONTROLLER_IDLE = 1'b0,
        CONTROLLER_BUSY = 1'b1
    } controller_state_t;

    // Section E: Host request and response structures
    // Logical SDRAM address: packed as {bank, row, column}.
    localparam int unsigned HOST_ADDRESS_WIDTH =
        SDRAM_BANK_ADDR_WIDTH + SDRAM_ROW_ADDR_WIDTH + SDRAM_COLUMN_ADDR_WIDTH;

    // Request from the host to the future controller.
    typedef struct packed {
        logic                          request_valid;
        logic                          read_not_write;
        logic [HOST_ADDRESS_WIDTH-1:0] address;
        logic [63:0]                   write_data;
        logic [7:0]                    write_strobe;
        logic                          response_ready;
    } host_request_t;

    // Response from the future controller to the host.
    typedef struct packed {
        logic                          request_ready;
        logic                          response_valid;
        logic [63:0]                   read_data;
        logic                          error_status;
    } host_response_t;

endpackage
