`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

module tb_phase7_2_top_integration;

    logic clk = 1'b0;
    logic reset_n = 1'b0;
    logic init_start = 1'b0;
    host_request_t host_request = '0;
    host_response_t host_response;
    logic initialization_done;
    logic command_issued;
    logic sdram_cke;
    logic sdram_cs_n;
    logic sdram_ras_n;
    logic sdram_cas_n;
    logic sdram_we_n;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] sdram_ba;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] sdram_a;
    logic [SDRAM_DQM_WIDTH-1:0] sdram_dqm;
    logic [SDRAM_DQM_WIDTH-1:0] datapath_dqm;
    tri [SDRAM_DATA_WIDTH-1:0] sdram_dq;
    logic model_error;
    logic model_mode_loaded;
    logic [31:0] model_refresh_count;
    logic dp_done;
    logic [HOST_READ_DATA_WIDTH-1:0] dp_read_data;
    logic dp_error;
    logic dp_write_burst_complete;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_bank;
    integer checks = 0;
    integer accepted_read_count = 0;
    integer accepted_write_count = 0;
    integer done_count = 0;
    integer write_event_count = 0;
    logic [SDRAM_DATA_WIDTH-1:0] expected_memory
        [0:3][0:15][0:31];
    integer random_seed = 32'h1A2B3C4D;
    integer randomized_write_count = 0;
    integer randomized_read_count = 0;
    integer unaligned_error_count = 0;

    localparam logic [HOST_ADDRESS_WIDTH-1:0] WRITE_A_ADDRESS =
        {2'b01, 13'h0007, 9'h000};
    localparam logic [HOST_ADDRESS_WIDTH-1:0] WRITE_B_ADDRESS =
        {2'b10, 13'h0009, 9'h004};
    localparam logic [HOST_WRITE_DATA_WIDTH-1:0] WRITE_A_DATA =
        64'hF00D_1234_5678_ABCD;
    localparam logic [HOST_WRITE_DATA_WIDTH-1:0] WRITE_B_DATA =
        64'hCAFE_BABE_1357_9BDF;
    localparam logic [HOST_WRITE_STROBE_WIDTH-1:0] WRITE_A_STROBE = 8'hA5;
    localparam logic [HOST_WRITE_STROBE_WIDTH-1:0] WRITE_B_STROBE = 8'hFF;
    localparam logic [HOST_READ_DATA_WIDTH-1:0] WRITE_A_EXPECTED =
        64'hF073_1272_B078_B0CD;
    localparam logic [HOST_READ_DATA_WIDTH-1:0] WRITE_B_EXPECTED =
        WRITE_B_DATA;

    always #5 clk = ~clk;

    sdram_controller_top #(
        .INIT_POWERUP_DELAY_CYCLES(8)
    ) dut (
        .clk(clk),
        .reset_n(reset_n),
        .init_start(init_start),
        .host_request(host_request),
        .host_response(host_response),
        .initialization_done(initialization_done),
        .command_issued(command_issued),
        .cke(sdram_cke),
        .sdram_cs_n(sdram_cs_n),
        .sdram_ras_n(sdram_ras_n),
        .sdram_cas_n(sdram_cas_n),
        .sdram_we_n(sdram_we_n),
        .sdram_ba(sdram_ba),
        .sdram_a(sdram_a),
        .datapath_dqm(datapath_dqm),
        .sdram_dqm(sdram_dqm),
        .sdram_dq(sdram_dq),
        .dp_bank(dp_bank),
        .dp_done(dp_done),
        .dp_read_data(dp_read_data),
        .dp_error(dp_error),
        .dp_write_burst_complete(dp_write_burst_complete),
        .dp_start_ready(1'b0)
    );

    tb_mt48lc16m16a2_model memory (
        .clk(clk),
        .reset_n(reset_n),
        .cke(sdram_cke),
        .cs_n(sdram_cs_n),
        .ras_n(sdram_ras_n),
        .cas_n(sdram_cas_n),
        .we_n(sdram_we_n),
        .bank(sdram_ba),
        .address(sdram_a),
        .dqm(sdram_dqm),
        .dq(sdram_dq),
        .model_error(model_error),
        .mode_loaded(model_mode_loaded),
        .refresh_count(model_refresh_count)
    );

    always @(posedge clk) begin
        if (reset_n) begin
            if (command_issued && {sdram_cs_n, sdram_ras_n,
                                   sdram_cas_n, sdram_we_n} == COMMAND_READ)
                accepted_read_count <= accepted_read_count + 1;
            if (command_issued && {sdram_cs_n, sdram_ras_n,
                                   sdram_cas_n, sdram_we_n} == COMMAND_WRITE)
                accepted_write_count <= accepted_write_count + 1;
            if (dp_done)
                done_count <= done_count + 1;
            if (dp_write_burst_complete)
                write_event_count <= write_event_count + 1;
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

    function automatic [31:0] next_random(input [31:0] state);
        begin
            next_random =
                state * 32'd1664525 + 32'd1013904223;
        end
    endfunction

    task automatic initialize_expected_memory;
        integer bank_index;
        integer row_index;
        integer column_index;
        begin
            for (bank_index = 0; bank_index < SDRAM_BANK_COUNT;
                 bank_index = bank_index + 1) begin
                for (row_index = 0; row_index < 16;
                     row_index = row_index + 1) begin
                    for (column_index = 0; column_index < 32;
                         column_index = column_index + 1) begin
                        expected_memory[bank_index][row_index][column_index] =
                            16'hA000 ^ (bank_index << 12) ^
                            (row_index << 4) ^ column_index;
                    end
                end
            end
        end
    endtask

    task automatic update_expected_write(
        input logic [HOST_ADDRESS_WIDTH-1:0] address,
        input logic [HOST_WRITE_DATA_WIDTH-1:0] data,
        input logic [HOST_WRITE_STROBE_WIDTH-1:0] strobe
    );
        integer bank_index;
        integer row_index;
        integer base_column;
        integer beat;
        integer target_column;
        begin
            bank_index = address[23:22];
            row_index = address[21:9];
            base_column = address[8:0];
            for (beat = 0; beat < SDRAM_BURST_LENGTH; beat = beat + 1) begin
                target_column =
                    (base_column & ~3) | ((base_column + beat) & 3);
                if (strobe[2*beat])
                    expected_memory[bank_index][row_index][target_column][7:0] =
                        data[16*beat +: 8];
                if (strobe[2*beat + 1])
                    expected_memory[bank_index][row_index][target_column][15:8] =
                        data[16*beat + 8 +: 8];
            end
        end
    endtask

    task automatic build_expected_read(
        input logic [HOST_ADDRESS_WIDTH-1:0] address,
        output logic [HOST_READ_DATA_WIDTH-1:0] expected_data
    );
        integer bank_index;
        integer row_index;
        integer base_column;
        integer beat;
        integer target_column;
        begin
            bank_index = address[23:22];
            row_index = address[21:9];
            base_column = address[8:0];
            expected_data = '0;
            for (beat = 0; beat < SDRAM_BURST_LENGTH;
                 beat = beat + 1) begin
                target_column =
                    (base_column & ~3) | ((base_column + beat) & 3);
                expected_data[16*beat +: 16] =
                    expected_memory[bank_index][row_index][target_column];
            end
        end
    endtask

    task automatic issue_host(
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

    task automatic wait_response(
        input logic [HOST_READ_DATA_WIDTH-1:0] expected_data
    );
        integer elapsed;
        begin
            elapsed = 0;
            while (host_response.response_valid !== 1'b1 &&
                   elapsed < 100) begin
                elapsed = elapsed + 1;
                @(negedge clk);
            end
            #1;
            check(host_response.response_valid,
                  "completed SDRAM operation produces a host response");
            if (host_response.read_data !== expected_data)
                $display("READBACK: expected=%016h actual=%016h model_error=%b",
                         expected_data, host_response.read_data, model_error);
            check(host_response.read_data == expected_data,
                  "host response contains the modeled SDRAM burst data");
            check(!host_response.error_status && !dp_error,
                  "valid modeled transfer completes without an error");
            check(!model_error,
                  "SDRAM command/DQ model reports no protocol or bus error");
            @(posedge clk);
            #1;
            check(!host_response.response_valid,
                  "host response handshake consumes the response exactly once");
        end
    endtask

    task automatic wait_write_response;
        integer elapsed;
        begin
            elapsed = 0;
            while (host_response.response_valid !== 1'b1 &&
                   elapsed < 100) begin
                elapsed = elapsed + 1;
                @(negedge clk);
            end
            #1;
            check(host_response.response_valid,
                  "completed WRITE produces a host response");
            check(host_response.read_data == '0,
                  "WRITE response returns zero read data");
            check(!host_response.error_status && !dp_error,
                  "valid modeled WRITE completes without an error");
            check(!model_error,
                  "SDRAM command/DQ model reports no WRITE protocol error");
            @(posedge clk);
            #1;
            check(!host_response.response_valid,
                  "host consumes the WRITE response exactly once");
        end
    endtask

    task automatic run_stalled_read_with_refresh(
        input logic [HOST_ADDRESS_WIDTH-1:0] address,
        input logic [HOST_READ_DATA_WIDTH-1:0] expected_data
    );
        integer elapsed;
        integer refresh_before;
        begin
            refresh_before = model_refresh_count;
            @(negedge clk);
            host_request.response_ready = 1'b0;
            issue_host(1'b1, address, '0, '0);

            elapsed = 0;
            while (host_response.response_valid !== 1'b1 &&
                   elapsed < 100) begin
                elapsed = elapsed + 1;
                @(negedge clk);
            end
            #1;
            check(host_response.response_valid &&
                  host_response.read_data == expected_data &&
                  !host_response.error_status,
                  "modeled READ response arrives while host backpressure is active");

            elapsed = 0;
            while (model_refresh_count == refresh_before &&
                   elapsed < 1000) begin
                @(posedge clk);
                #1;
                elapsed = elapsed + 1;
                check(host_response.response_valid &&
                      host_response.read_data == expected_data,
                      "physical refresh service preserves the stalled READ response");
            end
            check(model_refresh_count == refresh_before + 1,
                  "a physical AUTO REFRESH command is serviced during backpressure");
            repeat (3) begin
                @(posedge clk);
                #1;
                check(host_response.response_valid &&
                      host_response.read_data == expected_data,
                      "READ response remains stable after refresh service");
            end
            check(!model_error,
                  "modeled refresh follows required bank precharge and remains legal");

            @(negedge clk);
            host_request.response_ready = 1'b1;
            @(posedge clk);
            #1;
            check(!host_response.response_valid,
                  "host consumes the stalled READ response after refresh");
        end
    endtask

    task automatic run_write_readback(
        input logic [HOST_ADDRESS_WIDTH-1:0] address,
        input logic [HOST_WRITE_DATA_WIDTH-1:0] data,
        input logic [HOST_WRITE_STROBE_WIDTH-1:0] strobe,
        input logic [HOST_READ_DATA_WIDTH-1:0] expected
    );
        begin
            issue_host(1'b0, address, data, strobe);
            wait_write_response();
            update_expected_write(address, data, strobe);
            issue_host(1'b1, address, '0, '0);
            wait_response(expected);
        end
    endtask

    task automatic wait_error_response;
        integer elapsed;
        begin
            elapsed = 0;
            while (host_response.response_valid !== 1'b1 &&
                   elapsed < 100) begin
                elapsed = elapsed + 1;
                @(negedge clk);
            end
            #1;
            check(host_response.response_valid,
                  "unaligned host request produces an error response");
            check(host_response.error_status,
                  "unaligned host request asserts error_status");
            check(host_response.read_data == '0,
                  "unaligned host request returns zero read data");
            @(posedge clk);
            #1;
            check(!host_response.response_valid,
                  "unaligned error response is consumed exactly once");
        end
    endtask

    task automatic run_randomized_scoreboard_transaction(
        input integer transaction_index
    );
        logic [HOST_ADDRESS_WIDTH-1:0] address;
        logic [HOST_WRITE_DATA_WIDTH-1:0] data;
        logic [HOST_WRITE_STROBE_WIDTH-1:0] strobe;
        logic [HOST_READ_DATA_WIDTH-1:0] expected_data;
        logic read_not_write;
        begin
            random_seed = next_random(random_seed);
            address[23:22] = random_seed[1:0];
            random_seed = next_random(random_seed);
            address[21:9] = {10'd0, random_seed[2:0]};
            random_seed = next_random(random_seed);
            address[8:0] =
                {4'd0, random_seed[2:0], 2'b00};
            random_seed = next_random(random_seed);
            data[31:0] = random_seed;
            random_seed = next_random(random_seed);
            data[63:32] = random_seed;
            random_seed = next_random(random_seed);
            strobe =
                (random_seed[0] ? 8'hFF :
                 random_seed[1] ? 8'hA5 :
                 random_seed[2] ? 8'h00 :
                                  random_seed[7:0]);
            random_seed = next_random(random_seed);
            read_not_write = random_seed[0];

            if (read_not_write) begin
                build_expected_read(address, expected_data);
                issue_host(1'b1, address, '0, '0);
                wait_response(expected_data);
                randomized_read_count = randomized_read_count + 1;
                check(!model_error,
                      "randomized READ returns model-consistent data");
            end else begin
                issue_host(1'b0, address, data, strobe);
                wait_write_response();
                update_expected_write(address, data, strobe);
                build_expected_read(address, expected_data);
                issue_host(1'b1, address, '0, '0);
                wait_response(expected_data);
                randomized_write_count = randomized_write_count + 1;
                randomized_read_count = randomized_read_count + 1;
                check(!model_error,
                      "randomized masked WRITE and readback remain model-consistent");
            end
        end
    endtask

    initial begin
        initialize_expected_memory();
        host_request.response_ready = 1'b1;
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
        #1;
        check(model_mode_loaded,
              "physical LOAD MODE REGISTER programs the SDRAM model for BL4/CL2");
        check(model_refresh_count == 2,
              "initialization issues both required physical AUTO REFRESH commands");
        check(sdram_dq === {SDRAM_DATA_WIDTH{1'bz}},
              "model and controller both release DQ while idle");

        run_write_readback(WRITE_A_ADDRESS, WRITE_A_DATA,
                           WRITE_A_STROBE, WRITE_A_EXPECTED);
        run_write_readback(WRITE_B_ADDRESS, WRITE_B_DATA,
                           WRITE_B_STROBE, WRITE_B_EXPECTED);
        run_stalled_read_with_refresh(WRITE_A_ADDRESS, WRITE_A_EXPECTED);

        check(accepted_write_count == 2 && accepted_read_count == 3,
              "modeled same-bank and cross-bank traffic traverses physical command pins");
        check(done_count == 5 && write_event_count == 2,
              "each burst completes once and each WRITE accounts once");
        check(model_refresh_count == 3,
              "initialization and stalled-response service each reach the SDRAM model");
        check(!model_error,
              "all modeled commands, burst data, and DQ ownership remain legal");
        check(sdram_dq === {SDRAM_DATA_WIDTH{1'bz}},
              "controller and SDRAM model release DQ after the final response");

        for (integer transaction_index = 0;
             transaction_index < 16;
             transaction_index = transaction_index + 1) begin
            run_randomized_scoreboard_transaction(transaction_index);
        end

        host_request.response_ready = 1'b1;
        issue_host(1'b1, {2'b11, 13'h0008, 9'h001},
                   '0, 8'h00);
        wait_error_response();
        unaligned_error_count = unaligned_error_count + 1;

        issue_host(1'b0, {2'b10, 13'h000A, 9'h003},
                   64'h0123_4567_89AB_CDEF, 8'hFF);
        wait_error_response();
        unaligned_error_count = unaligned_error_count + 1;

        check(randomized_write_count >= 1 &&
              randomized_read_count >= 16,
              "randomized traffic includes masked writes and readback operations");
        check(unaligned_error_count == 2,
              "directed READ and WRITE unaligned requests return one error each");
        check(!model_error,
              "randomized scoreboard traffic and unaligned errors introduce no model protocol error");

        $display("PASS: Phase 7.2.6 modeled top integration tests completed: %0d checks",
                 checks);
        $display("PASS: Phase 7.5 complete top-level integration completed: %0d checks, %0d randomized writes, %0d randomized reads, %0d unaligned errors",
                 checks, randomized_write_count,
                 randomized_read_count, unaligned_error_count);
        $finish;
    end

    initial begin
        #300000;
        $display("FAIL: Phase 7.2.6 modeled top integration timeout");
        $fatal(1);
    end

    initial begin
        $dumpfile("sim/waveforms/phase7_2_top_integration.vcd");
        $dumpvars(0, tb_phase7_2_top_integration);
    end

endmodule

module tb_mt48lc16m16a2_model (
    input  logic clk,
    input  logic reset_n,
    input  logic cke,
    input  logic cs_n,
    input  logic ras_n,
    input  logic cas_n,
    input  logic we_n,
    input  logic [SDRAM_BANK_ADDR_WIDTH-1:0] bank,
    input  logic [SDRAM_ADDR_PIN_WIDTH-1:0] address,
    input  logic [SDRAM_DQM_WIDTH-1:0] dqm,
    inout  wire [SDRAM_DATA_WIDTH-1:0] dq,
    output logic model_error,
    output logic mode_loaded,
    output integer refresh_count
);

    logic [SDRAM_DATA_WIDTH-1:0] memory [0:3][0:15][0:31];
    logic [SDRAM_BANK_COUNT-1:0] bank_active;
    logic [SDRAM_ROW_ADDR_WIDTH-1:0] active_row [0:3];
    logic write_active;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] write_bank;
    logic [SDRAM_ROW_ADDR_WIDTH-1:0] write_row;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] write_column;
    logic [2:0] write_beat;
    logic read_active;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] read_bank;
    logic [SDRAM_ROW_ADDR_WIDTH-1:0] read_row;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] read_column;
    logic [2:0] read_beat;
    logic [1:0] read_delay;
    logic [SDRAM_DQM_WIDTH-1:0] read_dqm_stage1;
    logic [SDRAM_DQM_WIDTH-1:0] read_dqm_stage2;
    logic [SDRAM_DQM_WIDTH-1:0] read_dqm_stage3;
    logic [SDRAM_DATA_WIDTH-1:0] read_word;
    logic [3:0] command;
    integer init_bank;
    integer init_row;
    integer init_column;
    integer current_column;

    function automatic integer bl4_column(
        input logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] base_column,
        input logic [2:0] beat
    );
        integer base_value;
        begin
            base_value = base_column;
            bl4_column = (base_value & ~3) | ((base_value + beat) & 3);
        end
    endfunction

    task automatic store_write_beat(
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] target_bank,
        input logic [SDRAM_ROW_ADDR_WIDTH-1:0] target_row,
        input logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] base_column,
        input logic [2:0] beat,
        input logic [SDRAM_DATA_WIDTH-1:0] data,
        input logic [SDRAM_DQM_WIDTH-1:0] mask
    );
        integer target_column;
        begin
            target_column = bl4_column(base_column, beat);
            if (target_bank >= 4 || target_row >= 16 ||
                target_column >= 32) begin
                model_error = 1'b1;
            end else if ((^data === 1'bx) || (^mask === 1'bx)) begin
                model_error = 1'b1;
            end else begin
                if (!mask[0])
                    memory[target_bank][target_row][target_column][7:0] =
                        data[7:0];
                if (!mask[1])
                    memory[target_bank][target_row][target_column][15:8] =
                        data[15:8];
            end
        end
    endtask

    assign command = {cs_n, ras_n, cas_n, we_n};
    assign dq[7:0] = (read_active && read_delay <= 2'd1 &&
                      !read_dqm_stage3[0])
                         ? read_word[7:0] : 8'bz;
    assign dq[15:8] = (read_active && read_delay <= 2'd1 &&
                       !read_dqm_stage3[1])
                          ? read_word[15:8] : 8'bz;

    always_comb begin
        read_word = '0;
        current_column = 0;
        if (read_active) begin
            current_column = bl4_column(read_column, read_beat);
            if (read_bank < 4 && read_row < 16 && current_column < 32)
                read_word = memory[read_bank][read_row][current_column];
        end
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            bank_active <= '0;
            write_active <= 1'b0;
            write_bank <= '0;
            write_row <= '0;
            write_column <= '0;
            write_beat <= '0;
            read_active <= 1'b0;
            read_bank <= '0;
            read_row <= '0;
            read_column <= '0;
            read_beat <= '0;
            read_delay <= '0;
            read_dqm_stage1 <= '0;
            read_dqm_stage2 <= '0;
            read_dqm_stage3 <= '0;
            mode_loaded <= 1'b0;
            model_error <= 1'b0;
            refresh_count <= 0;
            for (init_bank = 0; init_bank < SDRAM_BANK_COUNT;
                 init_bank = init_bank + 1) begin
                active_row[init_bank] <= '0;
                for (init_row = 0; init_row < 16; init_row = init_row + 1) begin
                    for (init_column = 0; init_column < 32;
                         init_column = init_column + 1) begin
                        memory[init_bank][init_row][init_column] =
                            16'hA000 ^ (init_bank << 12) ^
                            (init_row << 4) ^ init_column;
                    end
                end
            end
        end else begin
            read_dqm_stage1 <= dqm;
            read_dqm_stage2 <= read_dqm_stage1;
            read_dqm_stage3 <= read_dqm_stage2;

            if (write_active) begin
                if (command != COMMAND_NOP &&
                    command != COMMAND_INHIBIT)
                    model_error <= 1'b1;
                store_write_beat(write_bank, write_row, write_column,
                                 write_beat, dq, dqm);
                if (write_beat == SDRAM_BURST_LENGTH - 1) begin
                    write_active <= 1'b0;
                    write_beat <= '0;
                end else begin
                    write_beat <= write_beat + 1'b1;
                end
            end else if (read_active) begin
                if (command != COMMAND_NOP &&
                    command != COMMAND_INHIBIT)
                    model_error <= 1'b1;
                if (read_delay > 1) begin
                    read_delay <= read_delay - 1'b1;
                end else if (read_delay == 1) begin
                    read_delay <= '0;
                    read_beat <= 3'd1;
                end else if (read_beat == SDRAM_BURST_LENGTH - 1) begin
                    read_active <= 1'b0;
                    read_beat <= '0;
                end else begin
                    read_beat <= read_beat + 1'b1;
                end
            end else if (cke && !cs_n) begin
                case (command)
                    COMMAND_ACTIVE: begin
                        if (bank_active[bank] || address >= 16) begin
                            model_error <= 1'b1;
                        end else begin
                            bank_active[bank] <= 1'b1;
                            active_row[bank] <= address[SDRAM_ROW_ADDR_WIDTH-1:0];
                        end
                    end

                    COMMAND_READ: begin
                        if (!mode_loaded || !bank_active[bank] ||
                            address[SDRAM_COLUMN_ADDR_WIDTH-1:0] >= 32 ||
                            address[1:0] != 2'b00) begin
                            model_error <= 1'b1;
                        end else begin
                            read_active <= 1'b1;
                            read_bank <= bank;
                            read_row <= active_row[bank];
                            read_column <=
                                address[SDRAM_COLUMN_ADDR_WIDTH-1:0];
                            read_beat <= '0;
                            read_delay <= SDRAM_CAS_LATENCY;
                        end
                    end

                    COMMAND_WRITE: begin
                        if (!mode_loaded || !bank_active[bank] ||
                            address[SDRAM_COLUMN_ADDR_WIDTH-1:0] >= 32 ||
                            address[1:0] != 2'b00) begin
                            model_error <= 1'b1;
                        end else begin
                            store_write_beat(bank, active_row[bank],
                                address[SDRAM_COLUMN_ADDR_WIDTH-1:0],
                                3'd0, dq, dqm);
                            write_active <= 1'b1;
                            write_bank <= bank;
                            write_row <= active_row[bank];
                            write_column <=
                                address[SDRAM_COLUMN_ADDR_WIDTH-1:0];
                            write_beat <= 3'd1;
                        end
                    end

                    COMMAND_PRECHARGE: begin
                        if (address[10]) begin
                            bank_active <= '0;
                        end else begin
                            bank_active[bank] <= 1'b0;
                        end
                    end

                    COMMAND_AUTO_REFRESH: begin
                        if (|bank_active) begin
                            model_error <= 1'b1;
                        end
                        refresh_count <= refresh_count + 1;
                    end

                    COMMAND_LOAD_MODE: begin
                        if (address[SDRAM_ADDR_PIN_WIDTH-1:0] !=
                            MODE_REGISTER_BL4_CL2)
                            model_error <= 1'b1;
                        else
                            mode_loaded <= 1'b1;
                    end

                    default: begin
                    end
                endcase
            end
        end
    end

endmodule
