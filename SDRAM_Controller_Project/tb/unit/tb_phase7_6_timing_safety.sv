`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

module tb_phase7_6_timing_safety;
    localparam integer TRAS_MAX_CYCLES =
        (TRAS_MAX_NS * 1000 + TARGET_CLOCK_PERIOD_PS - 1) /
        TARGET_CLOCK_PERIOD_PS;
    localparam integer TRAS_WARNING_LEAD_CYCLES = 32;
    localparam integer TRAS_WARNING_AGE =
        TRAS_MAX_CYCLES - TRAS_WARNING_LEAD_CYCLES;

    logic clk;
    logic reset_n;
    host_request_t host_request;
    host_response_t host_response;
    logic initialization_done;
    logic init_cmd_valid;
    sdram_command_t init_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] init_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] init_address;
    logic init_cmd_ready;
    logic host_timing_approved;
    logic refresh_timing_approved;
    logic maintenance_timing_approved;
    logic refresh_req_valid;
    logic refresh_req_ready;
    logic refresh_service_done;
    logic cmd_valid;
    logic cmd_ready;
    sdram_command_t cmd_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] cmd_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] cmd_address;
    logic dp_desc_valid;
    logic dp_desc_write;
    logic [HOST_WRITE_DATA_WIDTH-1:0] dp_desc_write_data;
    logic [HOST_WRITE_STROBE_WIDTH-1:0] dp_desc_write_strobe;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_desc_bank;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] dp_desc_column;
    logic dp_cancel;
    logic dp_column_fire;
    logic dp_command_match;
    logic dp_command_mismatch;
    logic dp_cancel_rejected;
    logic dp_protocol_error;
    logic dp_start_valid;
    logic dp_is_write;
    logic [HOST_WRITE_DATA_WIDTH-1:0] dp_write_data;
    logic [HOST_WRITE_STROBE_WIDTH-1:0] dp_write_strobe;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_bank;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] dp_column;
    logic dp_busy;
    logic dp_start_ready;
    logic dp_done;
    logic [HOST_READ_DATA_WIDTH-1:0] dp_read_data;
    logic dp_error;
    logic dp_write_burst_complete;
    logic [3:0] scheduler_state;
    logic timing_violation;
    timing_violation_t violation_code;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] violation_bank;

    integer check_count;
    integer command_count;
    integer precharge_count;
    integer precharge_all_count;
    integer auto_refresh_count;
    integer maximum_warning_to_precharge_cycles;
    logic [SDRAM_BANK_COUNT-1:0] precharged_banks;
    sdram_command_t last_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] last_bank;
    logic last_precharge_all;
    logic [13:0] last_precharge_age;
    logic [13:0] last_precharge_all_max_age;

    sdram_command_scheduler dut (
        .clk(clk),
        .reset_n(reset_n),
        .host_request(host_request),
        .host_response(host_response),
        .initialization_done(initialization_done),
        .init_cmd_valid(init_cmd_valid),
        .init_command(init_command),
        .init_bank(init_bank),
        .init_address(init_address),
        .init_cmd_ready(init_cmd_ready),
        .host_timing_approved(host_timing_approved),
        .refresh_timing_approved(refresh_timing_approved),
        .maintenance_timing_approved(maintenance_timing_approved),
        .refresh_req_valid(refresh_req_valid),
        .refresh_req_ready(refresh_req_ready),
        .refresh_service_done(refresh_service_done),
        .cmd_valid(cmd_valid),
        .cmd_ready(cmd_ready),
        .cmd_command(cmd_command),
        .cmd_bank(cmd_bank),
        .cmd_address(cmd_address),
        .dp_desc_valid(dp_desc_valid),
        .dp_desc_ready(1'b1),
        .dp_desc_write(dp_desc_write),
        .dp_desc_write_data(dp_desc_write_data),
        .dp_desc_write_strobe(dp_desc_write_strobe),
        .dp_desc_bank(dp_desc_bank),
        .dp_desc_column(dp_desc_column),
        .dp_busy(dp_busy),
        .dp_cancel(dp_cancel),
        .dp_column_fire(dp_column_fire),
        .dp_command_match(dp_command_match),
        .dp_command_mismatch(dp_command_mismatch),
        .dp_cancel_rejected(dp_cancel_rejected),
        .dp_protocol_error(dp_protocol_error),
        .dp_start_valid(dp_start_valid),
        .dp_start_ready(dp_start_ready),
        .dp_is_write(dp_is_write),
        .dp_write_data(dp_write_data),
        .dp_write_strobe(dp_write_strobe),
        .dp_bank(dp_bank),
        .dp_column(dp_column),
        .dp_done(dp_done),
        .dp_read_data(dp_read_data),
        .dp_error(dp_error),
        .dp_write_burst_complete(dp_write_burst_complete),
        .scheduler_state(scheduler_state),
        .timing_violation(timing_violation),
        .violation_code(violation_code),
        .violation_bank(violation_bank)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    always @(posedge clk) begin
        if (!reset_n) begin
            command_count = 0;
            precharge_count = 0;
            precharge_all_count = 0;
            auto_refresh_count = 0;
            precharged_banks = '0;
            last_command = COMMAND_NOP;
            last_bank = '0;
            last_precharge_all = 1'b0;
            last_precharge_age = '0;
            last_precharge_all_max_age = '0;
        end else if (cmd_valid && cmd_ready) begin
            command_count = command_count + 1;
            last_command = cmd_command;
            last_bank = cmd_bank;
            if (cmd_command == COMMAND_PRECHARGE) begin
                precharge_count = precharge_count + 1;
                last_precharge_all = cmd_address[10];
                if (cmd_address[10]) begin
                    precharge_all_count = precharge_all_count + 1;
                    last_precharge_all_max_age = '0;
                    for (integer bank_index = 0;
                         bank_index < SDRAM_BANK_COUNT;
                         bank_index = bank_index + 1) begin
                        if (dut.bank_active_vector[bank_index]) begin
                            precharged_banks[bank_index] = 1'b1;
                            if (dut.tras_age_vector[bank_index*14 +: 14] >
                                last_precharge_all_max_age)
                                last_precharge_all_max_age =
                                    dut.tras_age_vector[bank_index*14 +: 14];
                                if (dut.tras_age_vector[bank_index*14 +: 14] >=
                                    TRAS_WARNING_AGE &&
                                    (dut.tras_age_vector[bank_index*14 +: 14] -
                                     TRAS_WARNING_AGE) >
                                        maximum_warning_to_precharge_cycles)
                                    maximum_warning_to_precharge_cycles =
                                        dut.tras_age_vector[bank_index*14 +: 14] -
                                        TRAS_WARNING_AGE;
                        end
                    end
                end else begin
                    precharged_banks[cmd_bank] = 1'b1;
                    last_precharge_age =
                        dut.tras_age_vector[cmd_bank*14 +: 14];
                    if (last_precharge_age >= TRAS_WARNING_AGE &&
                        (last_precharge_age - TRAS_WARNING_AGE) >
                            maximum_warning_to_precharge_cycles)
                        maximum_warning_to_precharge_cycles =
                            last_precharge_age - TRAS_WARNING_AGE;
                end
            end else if (cmd_command == COMMAND_AUTO_REFRESH) begin
                auto_refresh_count = auto_refresh_count + 1;
            end
        end
    end

    task automatic require(input logic condition, input string message);
        begin
            check_count = check_count + 1;
            if (condition !== 1'b1) begin
                $display("FAIL [Phase 7.6 check %0d at %0t]: %s",
                         check_count, $time, message);
                $fatal(1, "PHASE7_6_TIMING_SAFETY_FAILURE");
            end
        end
    endtask

    task automatic tick;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    task automatic start_case;
        begin
            @(negedge clk);
            reset_n = 1'b0;
            host_request = '0;
            host_request.response_ready = 1'b1;
            initialization_done = 1'b1;
            init_cmd_valid = 1'b0;
            init_command = COMMAND_NOP;
            init_bank = '0;
            init_address = '0;
            host_timing_approved = 1'b1;
            refresh_timing_approved = 1'b1;
            maintenance_timing_approved = 1'b1;
            refresh_req_valid = 1'b0;
            cmd_ready = 1'b1;
            dp_start_ready = 1'b0;
            dp_busy = 1'b0;
            dp_done = 1'b0;
            dp_read_data = '0;
            dp_error = 1'b0;
            dp_write_burst_complete = 1'b0;
            repeat (2) tick();
            @(negedge clk);
            reset_n = 1'b1;
            tick();
        end
    endtask

    task automatic send_request(
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] bank,
        input logic [SDRAM_ROW_ADDR_WIDTH-1:0] row,
        input logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] column,
        input logic read_not_write
    );
        integer elapsed;
        begin
            @(negedge clk);
            host_request.request_valid = 1'b1;
            host_request.read_not_write = read_not_write;
            host_request.address = {bank, row, column};
            host_request.write_data = '0;
            host_request.write_strobe = '0;
            elapsed = 0;
            while (host_response.request_ready !== 1'b1 && elapsed < 100) begin
                tick();
                elapsed = elapsed + 1;
            end
            require(host_response.request_ready === 1'b1,
                    "host request admission remains available for the bounded test");
            @(posedge clk);
            #1;
            @(negedge clk);
            host_request.request_valid = 1'b0;
        end
    endtask

    task automatic wait_for_command(
        input sdram_command_t expected,
        input integer maximum_cycles
    );
        integer elapsed;
        begin
            elapsed = 0;
            while ((!cmd_valid || cmd_command !== expected) &&
                   elapsed < maximum_cycles) begin
                tick();
                elapsed = elapsed + 1;
            end
            require(cmd_valid && cmd_command === expected,
                    $sformatf("command %0d is presented within %0d cycles",
                              expected, maximum_cycles));
        end
    endtask

    task automatic accept_command(
        input sdram_command_t expected,
        input integer maximum_cycles
    );
        begin
            wait_for_command(expected, maximum_cycles);
            require(!timing_violation,
                    "accepted command is not presented through a timing violation");
            @(posedge clk);
            #1;
            require(last_command === expected,
                    "the expected command is accepted exactly at the handshake");
        end
    endtask

    task automatic complete_datapath(input integer completion_delay);
        begin
            repeat (completion_delay) tick();
            @(negedge clk);
            dp_done = 1'b1;
            tick();
            @(negedge clk);
            dp_done = 1'b0;
        end
    endtask

    task automatic read_transaction(
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] bank,
        input logic [SDRAM_ROW_ADDR_WIDTH-1:0] row,
        input integer completion_delay,
        input logic open_row
    );
        begin
            send_request(bank, row, '0, 1'b1);
            if (open_row)
                accept_command(COMMAND_ACTIVE, 32);
            accept_command(COMMAND_READ, 32);
            complete_datapath(completion_delay);
        end
    endtask

    task automatic set_bank_age(
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] bank,
        input integer age
    );
        begin
            @(negedge clk);
            dut.timing_controller.bank_tras_max_age[bank] = age;
        end
    endtask

    initial begin
        check_count = 0;
        maximum_warning_to_precharge_cycles = 0;
        reset_n = 1'b0;
        host_request = '0;
        initialization_done = 1'b1;
        init_cmd_valid = 1'b0;
        init_command = COMMAND_NOP;
        init_bank = '0;
        init_address = '0;
        host_timing_approved = 1'b1;
        refresh_timing_approved = 1'b1;
        maintenance_timing_approved = 1'b1;
        refresh_req_valid = 1'b0;
        cmd_ready = 1'b1;
        dp_start_ready = 1'b0;
        dp_busy = 1'b0;
        dp_done = 1'b0;
        dp_read_data = '0;
        dp_error = 1'b0;
        dp_write_burst_complete = 1'b0;

        start_case();
        read_transaction(2'd0, 13'h0010, 2, 1'b1);
        set_bank_age(2'd0, TRAS_WARNING_AGE - 1);
        tick();
        require(dut.tras_warning[0] &&
                dut.tras_age_vector[13:0] === TRAS_WARNING_AGE,
                "normal operation asserts the per-bank warning at the configured boundary");
        accept_command(COMMAND_PRECHARGE, 8);
        require(!last_precharge_all && last_bank == 2'd0 &&
                last_precharge_age < TRAS_MAX_CYCLES,
                "normal tRAS maintenance accepts PRECHARGE before the 12,000-cycle limit");

        start_case();
        host_request.response_ready = 1'b0;
        send_request(2'd0, 13'h0020, '0, 1'b1);
        accept_command(COMMAND_ACTIVE, 32);
        cmd_ready = 1'b0;
        wait_for_command(COMMAND_READ, 32);
        set_bank_age(2'd0, TRAS_WARNING_AGE - 1);
        tick();
        repeat (3) begin
            tick();
            require(cmd_valid && cmd_command == COMMAND_READ && !cmd_ready,
                    "bounded READ command backpressure preserves the locked command");
        end
        @(negedge clk);
        cmd_ready = 1'b1;
        accept_command(COMMAND_READ, 4);
        complete_datapath(5);
        cmd_ready = 1'b1;
        maintenance_timing_approved = 1'b0;
        begin : wait_for_tras_query
            integer elapsed;
            elapsed = 0;
            while (scheduler_state !== 4'd14 && elapsed < 16) begin
                tick();
                elapsed = elapsed + 1;
            end
            require(scheduler_state === 4'd14,
                    "bounded READ completion reaches tRAS maintenance query");
        end
        repeat (3) begin
            tick();
            require(!cmd_valid && scheduler_state === 4'd14,
                    "maintenance approval backpressure does not issue an unapproved command");
        end
        maintenance_timing_approved = 1'b1;
        cmd_ready = 1'b0;
        wait_for_command(COMMAND_PRECHARGE, 8);
        repeat (3) begin
            tick();
            require(cmd_valid && cmd_command == COMMAND_PRECHARGE && !cmd_ready,
                    "bounded PRECHARGE-stage backpressure preserves its command payload");
        end
        @(negedge clk);
        cmd_ready = 1'b1;
        accept_command(COMMAND_PRECHARGE, 2);
        require(last_precharge_age < TRAS_MAX_CYCLES,
                "delayed READ, approval, and command backpressure remain inside tRAS(max)");
        require(host_response.response_valid,
                "host response backpressure does not block tRAS maintenance");

        start_case();
        send_request(2'd0, 13'h0040, '0, 1'b0);
        accept_command(COMMAND_ACTIVE, 32);
        accept_command(COMMAND_WRITE, 32);
        set_bank_age(2'd0, TRAS_WARNING_AGE - 1);
        tick();
        require(dut.tras_warning[0] && scheduler_state === 4'd7,
                "WRITE datapath remains active while its bank reaches the tRAS warning");
        repeat (2) tick();
        require(dut.timing_controller.bank_write_pending[0],
                "PRECHARGE waits for the four-beat WRITE datapath to finish");
        @(negedge clk);
        dp_write_burst_complete = 1'b1;
        dp_done = 1'b1;
        tick();
        @(negedge clk);
        dp_write_burst_complete = 1'b0;
        dp_done = 1'b0;
        require(dut.timing_controller.bank_write_data_valid[0] &&
                dut.timing_controller.bank_write_data_age[0] === 0,
                "WRITE recovery starts when the final data beat completes");
        tick();
        require(scheduler_state === 4'd14 && !cmd_valid &&
                dut.timing_controller.bank_write_data_age[0] === 1,
                "tWR blocks maintenance PRECHARGE before its recovery interval");
        tick();
        require(scheduler_state === 4'd14 && !cmd_valid &&
                dut.timing_controller.bank_write_data_age[0] >= 2,
                "scheduler keeps PRECHARGE pending until tWR is satisfied");
        accept_command(COMMAND_PRECHARGE, 4);
        require(last_precharge_age < TRAS_MAX_CYCLES,
                "WRITE completion and tWR recovery remain inside tRAS(max)");

        start_case();
        for (integer bank = 0; bank < SDRAM_BANK_COUNT; bank = bank + 1)
            read_transaction(bank[SDRAM_BANK_ADDR_WIDTH-1:0],
                             13'h0080 + bank, 1, 1'b1);
        @(negedge clk);
        for (integer age_bank = 0;
             age_bank < SDRAM_BANK_COUNT;
             age_bank = age_bank + 1)
            dut.timing_controller.bank_tras_max_age[age_bank] =
                TRAS_WARNING_AGE - 1;
        tick();
        require(dut.tras_warning === {SDRAM_BANK_COUNT{1'b1}},
                "all four active banks can request tRAS(max) maintenance together");
        for (integer expected_bank = 0;
             expected_bank < SDRAM_BANK_COUNT;
             expected_bank = expected_bank + 1) begin
            accept_command(COMMAND_PRECHARGE, 8);
            require(last_bank === expected_bank[SDRAM_BANK_ADDR_WIDTH-1:0] &&
                    last_precharge_age < TRAS_MAX_CYCLES,
                    "each simultaneously warned bank is precharged legally before its deadline");
        end
        require(precharged_banks === {SDRAM_BANK_COUNT{1'b1}},
                "simultaneous tRAS maintenance services every active bank");

        start_case();
        for (integer bank = 0; bank < SDRAM_BANK_COUNT; bank = bank + 1)
            read_transaction(bank[SDRAM_BANK_ADDR_WIDTH-1:0],
                             13'h0100 + bank, 1, 1'b1);
        @(negedge clk);
        for (integer age_bank = 0;
             age_bank < SDRAM_BANK_COUNT;
             age_bank = age_bank + 1)
            dut.timing_controller.bank_tras_max_age[age_bank] =
                TRAS_WARNING_AGE - (age_bank * 2) - 1;
        tick();
        require(dut.tras_warning[0],
                "oldest open bank requests maintenance in the multi-bank case");
        @(negedge clk);
        refresh_req_valid = 1'b1;
        require(refresh_req_ready,
                "refresh demand can arrive concurrently with tRAS maintenance");
        @(posedge clk);
        #1;
        @(negedge clk);
        refresh_req_valid = 1'b0;
        require(dut.refresh_pending,
                "refresh demand remains queued while tRAS safety has priority");
        begin : wait_for_refresh_done
            integer elapsed;
            elapsed = 0;
            while (!refresh_service_done && elapsed < 64) begin
                tick();
                elapsed = elapsed + 1;
            end
            require(refresh_service_done,
                    "refresh is serviced after the urgent tRAS PRECHARGE path");
        end
        require(precharge_count >= 2 && precharge_all_count >= 1 &&
                auto_refresh_count == 1,
                "multi-bank refresh conflict closes banks and issues one AUTO REFRESH");
        require(precharged_banks === {SDRAM_BANK_COUNT{1'b1}},
                "all active banks are recorded as precharged");
        require(last_precharge_all_max_age < TRAS_MAX_CYCLES,
                "PRECHARGE ALL closes every active bank before its tRAS(max) deadline");
        require(maximum_warning_to_precharge_cycles <
                    TRAS_WARNING_LEAD_CYCLES,
                "every observed warning-to-PRECHARGE delay fits within the 32-cycle lead");

        $display("PASS: Phase 7.6 timing safety tests completed: %0d checks; warning age %0d; limit %0d cycles",
                 check_count, TRAS_WARNING_AGE, TRAS_MAX_CYCLES);
        $display("  Maximum observed warning-to-PRECHARGE delay: %0d cycles",
                 maximum_warning_to_precharge_cycles);
        $finish;
    end

    initial begin
        #5_000_000;
        $display("FAIL: Phase 7.6 timing safety testbench timeout");
        $fatal(1, "PHASE7_6_TIMING_SAFETY_TIMEOUT");
    end

    initial begin
        $dumpfile("sim/waveforms/phase7_6_timing_safety.vcd");
        $dumpvars(0, tb_phase7_6_timing_safety);
    end
endmodule
