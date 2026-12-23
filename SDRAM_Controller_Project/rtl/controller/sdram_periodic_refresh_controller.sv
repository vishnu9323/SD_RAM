`timescale 1ns/1ps

// Produces one queued refresh demand per configured interval. The request
// remains represented until the scheduler accepts it, and another demand is
// not presented while the accepted request is awaiting refresh_service_done.
module sdram_periodic_refresh_controller #(
    parameter int unsigned REFRESH_INTERVAL_CYCLES =
        sdram_timing_pkg::TREFI_CYCLES,
    parameter int unsigned PENDING_COUNT_WIDTH = 32
) (
    input  logic clk,
    input  logic reset_n,
    input  logic initialization_done,

    output logic refresh_req_valid,
    input  logic refresh_req_ready,
    input  logic refresh_service_done,
    input  logic refresh_command_accepted,

    output logic [PENDING_COUNT_WIDTH-1:0] pending_request_count,
    output logic refresh_request_overflow
);

    localparam int unsigned AGE_WIDTH =
        (REFRESH_INTERVAL_CYCLES > 1) ? $clog2(REFRESH_INTERVAL_CYCLES) : 1;

    logic interval_armed;
    logic [AGE_WIDTH-1:0] interval_age;
    logic request_inflight;
    logic interval_due;
    logic request_fire;

    assign interval_due = initialization_done && interval_armed &&
        (interval_age == REFRESH_INTERVAL_CYCLES - 1) &&
        !refresh_command_accepted;

    // A due event can be offered in the cycle before its counter edge. That
    // gives the request a full ready/valid handshake at the interval boundary.
    assign refresh_req_valid = initialization_done && !request_inflight &&
        ((pending_request_count != '0) || interval_due);
    assign request_fire = refresh_req_valid && refresh_req_ready;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            interval_armed <= 1'b0;
            interval_age <= '0;
            request_inflight <= 1'b0;
            pending_request_count <= '0;
            refresh_request_overflow <= 1'b0;
        end else if (!initialization_done) begin
            interval_armed <= 1'b0;
            interval_age <= '0;
            request_inflight <= 1'b0;
            pending_request_count <= '0;
            refresh_request_overflow <= 1'b0;
        end else begin
            if (!interval_armed) begin
                interval_armed <= 1'b1;
                interval_age <= '0;
            end else if (refresh_command_accepted || interval_due) begin
                // Align the periodic phase to the real AUTO REFRESH command
                // handshake, not to an early request or its later completion.
                interval_age <= '0;
            end else begin
                interval_age <= interval_age + 1'b1;
            end

            if (request_fire)
                request_inflight <= 1'b1;
            else if (refresh_service_done)
                request_inflight <= 1'b0;

            case ({interval_due, request_fire})
                2'b10: begin
                    if (&pending_request_count)
                        refresh_request_overflow <= 1'b1;
                    else
                        pending_request_count <= pending_request_count + 1'b1;
                end
                2'b01: begin
                    if (pending_request_count != '0)
                        pending_request_count <= pending_request_count - 1'b1;
                end
                // A due event and handshake in the same cycle net to zero.
                default: begin
                end
            endcase
        end
    end

endmodule
