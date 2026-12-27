`timescale 1ns/1ps

import sdram_pkg::*;

// Phase 7.2.2/7.2.3 physical burst datapath. The descriptor slot owns WRITE
// payload; this module serializes WRITE beats and captures READ beats.
module sdram_datapath (
    input  logic                             clk,
    input  logic                             reset_n,
    input  logic                             descriptor_busy,
    input  logic                             descriptor_write,
    input  logic [SDRAM_BANK_ADDR_WIDTH-1:0] descriptor_bank,
    input  logic [HOST_WRITE_DATA_WIDTH-1:0] descriptor_write_data,
    input  logic [HOST_WRITE_STROBE_WIDTH-1:0] descriptor_write_strobe,
    input  logic [SDRAM_DATA_WIDTH-1:0]      dp_dq_in,
    input  logic                             write_command_valid,
    input  logic                             dp_column_fire,

    output logic [SDRAM_DATA_WIDTH-1:0]      dp_dq_out,
    output logic                             dp_dq_oe,
    output logic [SDRAM_DQM_WIDTH-1:0]       dp_dqm,
    output logic                             dp_write_burst_complete,
    output logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_write_burst_bank,
    output logic [HOST_READ_DATA_WIDTH-1:0]  dp_read_data,
    output logic                             dp_done
);

    typedef enum logic [2:0] {
        DP_IDLE        = 3'b000,
        DP_WRITE_BURST = 3'b001,
        DP_WRITE_HOLD  = 3'b010,
        DP_READ_WAIT   = 3'b011,
        DP_READ_BURST  = 3'b100,
        DP_READ_HOLD   = 3'b101
    } datapath_state_t;

    datapath_state_t state;
    logic [1:0] beat_index;
    logic [1:0] read_latency_count;
    logic [HOST_READ_DATA_WIDTH-1:0] read_data_reg;

    assign dp_read_data = read_data_reg;

    always_comb begin
        dp_dq_out = '0;
        dp_dq_oe = 1'b0;
        dp_dqm = '0;
        dp_write_burst_complete = 1'b0;
        dp_write_burst_bank = descriptor_bank;

        if (reset_n) begin
            case (state)
                DP_IDLE: begin
                    if (descriptor_busy && descriptor_write &&
                        write_command_valid) begin
                        dp_dq_out = descriptor_write_data[15:0];
                        dp_dq_oe = 1'b1;
                        dp_dqm = ~descriptor_write_strobe[1:0];
                    end
                end

                DP_WRITE_BURST: begin
                    dp_dq_out =
                        descriptor_write_data[beat_index*SDRAM_DATA_WIDTH
                                              +: SDRAM_DATA_WIDTH];
                    dp_dq_oe = 1'b1;
                    dp_dqm =
                        ~descriptor_write_strobe[beat_index*SDRAM_DQM_WIDTH
                                                 +: SDRAM_DQM_WIDTH];
                    dp_write_burst_complete = (beat_index == 2'd3);
                end

                DP_WRITE_HOLD: begin
                    dp_dq_out = descriptor_write_data[3*SDRAM_DATA_WIDTH
                                                       +: SDRAM_DATA_WIDTH];
                    dp_dq_oe = 1'b1;
                    dp_dqm = ~descriptor_write_strobe[6 +: SDRAM_DQM_WIDTH];
                end

                default: begin
                    dp_dq_out = '0;
                    dp_dq_oe = 1'b0;
                    dp_dqm = '0;
                    dp_write_burst_complete = 1'b0;
                end
            endcase
        end
    end

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state <= DP_IDLE;
            beat_index <= 2'd0;
            read_latency_count <= 2'd0;
            read_data_reg <= '0;
            dp_done <= 1'b0;
        end else begin
            dp_done <= 1'b0;

            case (state)
                DP_IDLE: begin
                    if (descriptor_busy && descriptor_write &&
                        write_command_valid && dp_column_fire) begin
                        // Beat 0 is sampled on this same WRITE command edge.
                        state <= DP_WRITE_BURST;
                        beat_index <= 2'd1;
                    end else if (descriptor_busy && !descriptor_write &&
                                 dp_column_fire) begin
                        // CL2 data is captured on n+2 through n+5.
                        state <= DP_READ_WAIT;
                        beat_index <= 2'd0;
                        read_latency_count <= SDRAM_CAS_LATENCY;
                        read_data_reg <= '0;
                    end
                end

                DP_WRITE_BURST: begin
                    if (beat_index == 2'd3) begin
                        state <= DP_WRITE_HOLD;
                        dp_done <= 1'b1;
                    end else begin
                        beat_index <= beat_index + 1'b1;
                    end
                end

                DP_READ_WAIT: begin
                    if (read_latency_count > 2'd1) begin
                        read_latency_count <= read_latency_count - 1'b1;
                    end else begin
                        read_data_reg[beat_index*SDRAM_DATA_WIDTH
                                      +: SDRAM_DATA_WIDTH] <= dp_dq_in;
                        beat_index <= 2'd1;
                        state <= DP_READ_BURST;
                    end
                end

                DP_READ_BURST: begin
                    read_data_reg[beat_index*SDRAM_DATA_WIDTH
                                  +: SDRAM_DATA_WIDTH] <= dp_dq_in;
                    if (beat_index == 2'd3) begin
                        state <= DP_READ_HOLD;
                        dp_done <= 1'b1;
                    end else begin
                        beat_index <= beat_index + 1'b1;
                    end
                end

                DP_WRITE_HOLD: begin
                    state <= DP_IDLE;
                    beat_index <= 2'd0;
                end

                DP_READ_HOLD: begin
                    state <= DP_IDLE;
                    beat_index <= 2'd0;
                    read_latency_count <= 2'd0;
                end

                default: begin
                    state <= DP_IDLE;
                    beat_index <= 2'd0;
                    read_latency_count <= 2'd0;
                end
            endcase
        end
    end

endmodule
