`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

module tb_phase7_2_4_event_integration;

    logic clk = 1'b0;
    logic reset_n = 1'b0;
    logic init_start = 1'b0;
    host_request_t host_request = '0;
    host_response_t host_response;
    logic initialization_done;
    logic cmd_valid;
    logic cmd_ready;
    sdram_command_t cmd_command;
    logic command_issued;
    logic [1:0] datapath_dqm;
    logic [1:0] sdram_dqm;
    tri [SDRAM_DATA_WIDTH-1:0] sdram_dq;
    logic dp_column_fire;
    logic dp_command_match;
    logic dp_is_write;
    logic [HOST_WRITE_DATA_WIDTH-1:0] dp_write_data;
    logic [HOST_WRITE_STROBE_WIDTH-1:0] dp_write_strobe;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_bank;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] dp_column;
    logic dp_done;
    logic [HOST_READ_DATA_WIDTH-1:0] dp_read_data;
    logic dp_error;
    logic dp_write_burst_complete;
    logic model_drive = 1'b0;
    logic [SDRAM_DATA_WIDTH-1:0] model_dq = '0;
    integer done_count = 0;
    integer write_event_count = 0;
    integer refresh_command_count = 0;
    integer refresh_service_count = 0;
    integer checks = 0;
    integer wait_count;

    localparam logic [HOST_ADDRESS_WIDTH-1:0] READ_ADDRESS =
        {2'b01, 13'h0007, 9'h000};
    localparam logic [HOST_ADDRESS_WIDTH-1:0] WRITE_ADDRESS =
        {2'b10, 13'h0009, 9'h004};
    localparam logic [HOST_WRITE_DATA_WIDTH-1:0] WRITE_PAYLOAD =
        64'hF00D_1234_5678_ABCD;
    localparam logic [HOST_WRITE_STROBE_WIDTH-1:0] WRITE_STROBE = 8'hA5;
    localparam logic [HOST_READ_DATA_WIDTH-1:0] READ_PAYLOAD =
        64'h0123_4567_89AB_CDEF;

    always #5 clk = ~clk;

    assign sdram_dq = model_drive
        ? model_dq
        : {SDRAM_DATA_WIDTH{1'bz}};

    sdram_controller_top #(
        .INIT_POWERUP_DELAY_CYCLES(8)
    ) dut (
        .clk(clk),
        .reset_n(reset_n),
        .init_start(init_start),
        .host_request(host_request),
        .host_response(host_response),
        .initialization_done(initialization_done),
        .cmd_valid(cmd_valid),
        .cmd_ready(cmd_ready),
        .cmd_command(cmd_command),
        .command_issued(command_issued),
        .datapath_dqm(datapath_dqm),
        .sdram_dqm(sdram_dqm),
        .sdram_dq(sdram_dq),
        .dp_column_fire(dp_column_fire),
        .dp_command_match(dp_command_match),
        .dp_start_ready(1'b0),
        .dp_is_write(dp_is_write),
        .dp_write_data(dp_write_data),
        .dp_write_strobe(dp_write_strobe),
        .dp_bank(dp_bank),
        .dp_column(dp_column),
        .dp_done(dp_done),
        .dp_read_data(dp_read_data),
        .dp_error(dp_error),
        .dp_write_burst_complete(dp_write_burst_complete)
    );

    always @(posedge clk) begin
        if (reset_n) begin
            if (dp_done)
                done_count <= done_count + 1;
            if (dp_write_burst_complete) begin
                write_event_count <= write_event_count + 1;
                if (dp_bank !== 2'b10 ||
                    dut.dp_write_burst_bank !== dp_bank) begin
                    $display("FAIL: WRITE event bank mismatch");
                    $fatal(1);
                end
            end
            if (initialization_done && command_issued &&
                cmd_command == COMMAND_AUTO_REFRESH)
                refresh_command_count <= refresh_command_count + 1;
            if (dut.refresh_service_done)
                refresh_service_count <= refresh_service_count + 1;
        end
    end

    task automatic check(input logic condition, input string message);
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                $display("FAIL: %s", message);
                $fatal(1);
            end
        end
    endtask

    task automatic send_request(
        input logic read_not_write,
        input logic [HOST_ADDRESS_WIDTH-1:0] address,
        input logic [HOST_WRITE_DATA_WIDTH-1:0] write_data,
        input logic [HOST_WRITE_STROBE_WIDTH-1:0] write_strobe
    );
        begin
            @(negedge clk);
            host_request.request_valid = 1'b1;
            host_request.read_not_write = read_not_write;
            host_request.address = address;
            host_request.write_data = write_data;
            host_request.write_strobe = write_strobe;
            wait (host_response.request_ready === 1'b1);
            @(posedge clk);
            #1;
            @(negedge clk);
            host_request.request_valid = 1'b0;
        end
    endtask

    task automatic accept_command(input sdram_command_t expected_command);
        begin
            wait (cmd_valid && cmd_command == expected_command);
            #1;
            check(cmd_ready && command_issued,
                  "scheduler command is accepted at the physical boundary");
            if ((expected_command == COMMAND_READ) ||
                (expected_command == COMMAND_WRITE)) begin
                check(dp_command_match && dp_column_fire,
                      "only a matching accepted column command fires the datapath");
            end else begin
                check(!dp_column_fire,
                      "non-column commands do not start a datapath burst");
            end
            @(posedge clk);
            #1;
        end
    endtask

    task automatic capture_read_payload;
        integer beat;
        begin
            model_drive = 1'b1;
            model_dq = READ_PAYLOAD[0 +: SDRAM_DATA_WIDTH];
            repeat (2) @(posedge clk);
            #1;
            check(dp_read_data[15:0] == READ_PAYLOAD[15:0],
                  "READ beat 0 is captured at n+2");
            for (beat = 1; beat < SDRAM_BURST_LENGTH; beat = beat + 1) begin
                @(negedge clk);
                model_dq =
                    READ_PAYLOAD[beat*SDRAM_DATA_WIDTH +: SDRAM_DATA_WIDTH];
                @(posedge clk);
                #1;
                check(dp_read_data[beat*SDRAM_DATA_WIDTH +: SDRAM_DATA_WIDTH] ==
                      READ_PAYLOAD[beat*SDRAM_DATA_WIDTH +: SDRAM_DATA_WIDTH],
                      "READ beat is captured in its matching host lane");
            end
            #1;
            check(dp_done && dp_read_data == READ_PAYLOAD,
                  "one completion follows the assembled four-beat READ");
            model_drive = 1'b0;
            @(posedge clk);
            #1;
            check(host_response.response_valid &&
                  host_response.read_data == READ_PAYLOAD &&
                  !host_response.error_status,
                  "datapath completion reaches the stable host response");
        end
    endtask

    task automatic finish_write;
        begin
            check(dp_write_data == WRITE_PAYLOAD &&
                  dp_write_strobe == WRITE_STROBE &&
                  dp_bank == WRITE_ADDRESS[HOST_ADDRESS_WIDTH-1 -: SDRAM_BANK_ADDR_WIDTH],
                  "stored descriptor reaches the integrated WRITE serializer");
            check(sdram_dq === WRITE_PAYLOAD[31:16] &&
                  datapath_dqm == ~WRITE_STROBE[3:2],
                  "accepted WRITE samples beat 0 and prepares beat 1 mask");
            @(posedge clk);
            #1;
            check(sdram_dq === WRITE_PAYLOAD[47:32] &&
                  datapath_dqm == ~WRITE_STROBE[5:4],
                  "WRITE beat 2 and its DQM lane are selected");
            @(posedge clk);
            #1;
            check(sdram_dq === WRITE_PAYLOAD[63:48] &&
                  datapath_dqm == ~WRITE_STROBE[7:6] &&
                  dp_write_burst_complete,
                  "beat 3 presents the single Phase 5 write-burst event");
            @(posedge clk);
            #1;
            check(dp_done && !dp_write_burst_complete &&
                  sdram_dq === WRITE_PAYLOAD[63:48],
                  "completion follows the final WRITE edge while DQ holds");
            @(posedge clk);
            #1;
            check(host_response.response_valid &&
                  !host_response.error_status,
                  "WRITE completion produces one successful host response");
        end
    endtask

    initial begin
        host_request.response_ready = 1'b0;
        repeat (3) @(posedge clk);
        @(negedge clk);
        reset_n = 1'b1;
        repeat (2) @(posedge clk);
        @(negedge clk);
        init_start = 1'b1;
        @(posedge clk);
        @(negedge clk);
        init_start = 1'b0;
        wait (initialization_done === 1'b1);

        send_request(1'b1, READ_ADDRESS, '0, '0);
        accept_command(COMMAND_ACTIVE);
        accept_command(COMMAND_READ);
        capture_read_payload();
        check(done_count == 1 && write_event_count == 0,
              "READ produces exactly one operation completion and no WRITE event");

        wait_count = 0;
        while (refresh_service_count == 0 && wait_count < 1000) begin
            @(posedge clk);
            #1;
            wait_count = wait_count + 1;
            check(host_response.response_valid &&
                  host_response.read_data == READ_PAYLOAD,
                  "maintenance proceeds without changing a stalled response");
        end
        check(refresh_command_count == 1 && refresh_service_count == 1,
              "periodic refresh is serviced while the host response is stalled");
        @(negedge clk);
        host_request.response_ready = 1'b1;
        @(posedge clk);
        #1;
        check(!host_response.response_valid,
              "host consumes the READ response after maintenance");

        @(negedge clk);
        host_request.response_ready = 1'b0;
        send_request(1'b0, WRITE_ADDRESS, WRITE_PAYLOAD, WRITE_STROBE);
        accept_command(COMMAND_ACTIVE);
        accept_command(COMMAND_WRITE);
        finish_write();
        check(done_count == 2 && write_event_count == 1 &&
              refresh_command_count == 1,
              "WRITE emits exactly one done and one bank-matched accounting event");
        repeat (3) begin
            @(posedge clk);
            #1;
            check(host_response.response_valid &&
                  !host_response.error_status,
                  "WRITE response remains stable under host backpressure");
        end

        $display("PASS: Phase 7.2.4 event integration tests completed: %0d checks",
                 checks);
        $finish;
    end

    initial begin
        #300000;
        $display("FAIL: Phase 7.2.4 event integration timeout");
        $fatal(1);
    end

    initial begin
        $dumpfile("sim/waveforms/phase7_2_4_event.vcd");
        $dumpvars(0, tb_phase7_2_4_event_integration);
    end

endmodule
