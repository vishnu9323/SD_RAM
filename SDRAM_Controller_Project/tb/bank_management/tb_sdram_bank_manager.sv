`timescale 1ns/1ps

import sdram_pkg::*;

module tb_sdram_bank_manager;
    localparam integer CLOCK_PERIOD_NS = 10;
    localparam integer RANDOM_TEST_COUNT = 1000;

    logic clk;
    logic reset_n;
    logic request_valid;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] request_bank;
    logic [SDRAM_ROW_ADDR_WIDTH-1:0] request_row;
    logic command_accepted;
    sdram_command_t accepted_command;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] accepted_bank;
    logic [SDRAM_ADDR_PIN_WIDTH-1:0] accepted_address;

    logic request_result_valid;
    bank_request_result_t request_result;
    bank_state_t selected_bank_state;
    logic [SDRAM_ROW_ADDR_WIDTH-1:0] selected_open_row;
    logic selected_bank_active;
    logic [SDRAM_BANK_COUNT-1:0] bank_active_vector;
    logic [SDRAM_BANK_COUNT*SDRAM_ROW_ADDR_WIDTH-1:0] bank_open_rows;

    bank_state_t reference_state [0:SDRAM_BANK_COUNT-1];
    logic [SDRAM_ROW_ADDR_WIDTH-1:0] reference_open_row [0:SDRAM_BANK_COUNT-1];
    integer cycle_count;
    integer check_count;
    logic [31:0] random_state;

    sdram_bank_manager dut (
        .clk(clk),
        .reset_n(reset_n),
        .request_valid(request_valid),
        .request_bank(request_bank),
        .request_row(request_row),
        .command_accepted(command_accepted),
        .accepted_command(accepted_command),
        .accepted_bank(accepted_bank),
        .accepted_address(accepted_address),
        .request_result_valid(request_result_valid),
        .request_result(request_result),
        .selected_bank_state(selected_bank_state),
        .selected_open_row(selected_open_row),
        .selected_bank_active(selected_bank_active),
        .bank_active_vector(bank_active_vector),
        .bank_open_rows(bank_open_rows)
    );

    initial begin
        clk = 1'b0;
        forever #(CLOCK_PERIOD_NS / 2) clk = ~clk;
    end

    task automatic require(input logic condition, input string message);
        begin
            check_count = check_count + 1;
            if (condition !== 1'b1) begin
                $display("FAIL [cycle %0d, check %0d]: %s",
                         cycle_count, check_count, message);
                $fatal(1, "BANK_MANAGER_TEST_FAILED");
            end
        end
    endtask

    task automatic check_snapshot(input string message);
        integer bank;
        begin
            for (bank = 0; bank < SDRAM_BANK_COUNT; bank = bank + 1) begin
                require(
                    bank_active_vector[bank] ===
                        (reference_state[bank] == BANK_ACTIVE),
                    $sformatf("%s: bank %0d state got=%b expected=%b",
                              message, bank, bank_active_vector[bank],
                              (reference_state[bank] == BANK_ACTIVE))
                );
                require(
                    bank_open_rows[
                        bank * SDRAM_ROW_ADDR_WIDTH +: SDRAM_ROW_ADDR_WIDTH
                    ] === reference_open_row[bank],
                    $sformatf("%s: bank %0d open row", message, bank)
                );
            end

            require((^bank_active_vector) !== 1'bx,
                    {message, ": active vector has no unknown bits"});
            require((^bank_open_rows) !== 1'bx,
                    {message, ": open-row vector has no unknown bits"});
        end
    endtask

    task automatic check_request_model(input string message);
        bank_request_result_t expected_result;
        logic expected_active;
        logic [SDRAM_ROW_ADDR_WIDTH-1:0] expected_open_row;
        begin
            if (!request_valid) begin
                expected_result = BANK_CLASS_IDLE;
                expected_active = 1'b0;
                expected_open_row = '0;
            end else begin
                expected_active = (reference_state[request_bank] == BANK_ACTIVE);
                expected_open_row = reference_open_row[request_bank];
                if (!expected_active)
                    expected_result = BANK_CLASS_IDLE;
                else if (expected_open_row == request_row)
                    expected_result = BANK_CLASS_ROW_HIT;
                else
                    expected_result = BANK_CLASS_ROW_CONFLICT;
            end

            require(request_result_valid === request_valid,
                    {message, ": request_result_valid"});
            require(request_result === expected_result,
                    {message, ": request classification"});
            require(selected_bank_state ===
                        (expected_active ? BANK_ACTIVE : BANK_IDLE),
                    {message, ": selected bank state"});
            require(selected_open_row === expected_open_row,
                    {message, ": selected open row"});
            require(selected_bank_active === expected_active,
                    {message, ": selected bank active flag"});
        end
    endtask

    task automatic reset_reference;
        integer bank;
        begin
            for (bank = 0; bank < SDRAM_BANK_COUNT; bank = bank + 1) begin
                reference_state[bank] = BANK_IDLE;
                reference_open_row[bank] = '0;
            end
        end
    endtask

    task automatic update_reference;
        integer bank;
        begin
            if (command_accepted) begin
                case (accepted_command)
                    COMMAND_ACTIVE: begin
                        reference_state[accepted_bank] = BANK_ACTIVE;
                        reference_open_row[accepted_bank] =
                            accepted_address[SDRAM_ROW_ADDR_WIDTH-1:0];
                    end

                    COMMAND_PRECHARGE: begin
                        if (accepted_address[10]) begin
                            for (bank = 0; bank < SDRAM_BANK_COUNT; bank = bank + 1) begin
                                reference_state[bank] = BANK_IDLE;
                                reference_open_row[bank] = '0;
                            end
                        end else begin
                            reference_state[accepted_bank] = BANK_IDLE;
                            reference_open_row[accepted_bank] = '0;
                        end
                    end

                    default: begin
                        // Accepted commands outside ACTIVE/PRECHARGE leave the model unchanged.
                    end
                endcase
            end
        end
    endtask

    task automatic set_request(
        input logic valid,
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] bank,
        input logic [SDRAM_ROW_ADDR_WIDTH-1:0] row
    );
        begin
            request_valid = valid;
            request_bank = bank;
            request_row = row;
        end
    endtask

    task automatic clock_event(
        input logic req_valid,
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] req_bank,
        input logic [SDRAM_ROW_ADDR_WIDTH-1:0] req_row,
        input logic accepted,
        input sdram_command_t command_value,
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] command_bank,
        input logic [SDRAM_ADDR_PIN_WIDTH-1:0] command_address,
        input string message
    );
        begin
            @(negedge clk);
            set_request(req_valid, req_bank, req_row);
            command_accepted = accepted;
            accepted_command = command_value;
            accepted_bank = command_bank;
            accepted_address = command_address;
            #1;

            // Classification before the active edge must use pre-edge records.
            check_request_model({message, ": pre-edge request"});

            @(posedge clk);
            cycle_count = cycle_count + 1;
            update_reference();
            #1;

            check_snapshot({message, ": post-edge records"});
            // The combinational result after the edge reflects any command update.
            check_request_model({message, ": post-edge request"});
        end
    endtask

    function automatic logic [31:0] xorshift32(input logic [31:0] value);
        logic [31:0] shifted;
        begin
            shifted = value ^ (value << 13);
            shifted = shifted ^ (shifted >> 17);
            xorshift32 = shifted ^ (shifted << 5);
        end
    endfunction

    initial begin
        integer bank;
        integer random_index;
        integer command_choice;
        logic [31:0] random_word;
        logic [SDRAM_BANK_ADDR_WIDTH-1:0] random_request_bank;
        logic [SDRAM_ROW_ADDR_WIDTH-1:0] random_request_row;
        logic [SDRAM_BANK_ADDR_WIDTH-1:0] random_command_bank;
        logic [SDRAM_ADDR_PIN_WIDTH-1:0] random_command_address;
        logic random_accept;
        sdram_command_t random_command;

        $dumpfile("sim/waveforms/phase4_bank_manager.vcd");
        $dumpvars(0, tb_sdram_bank_manager);

        clk = 1'b0;
        reset_n = 1'b1;
        request_valid = 1'b0;
        request_bank = '0;
        request_row = '0;
        command_accepted = 1'b0;
        accepted_command = COMMAND_INHIBIT;
        accepted_bank = '0;
        accepted_address = '0;
        cycle_count = 0;
        check_count = 0;
        random_state = 32'h4D595DF4;
        reset_reference();

        // Force a real asynchronous reset edge before checking initialized outputs.
        #1 reset_n = 1'b0;
        #1;
        check_snapshot("asynchronous reset");
        set_request(1'b0, '0, '0);
        check_request_model("invalid request after reset");
        repeat (2) @(posedge clk);
        @(negedge clk);
        reset_n = 1'b1;

        $display("TEST: ACTIVE, row hit, and row conflict");
        clock_event(1'b1, 2'd0, 13'd100, 1'b1, COMMAND_ACTIVE,
                    2'd0, 13'd100, "ACTIVE bank 0 row 100");
        require(request_result === BANK_CLASS_ROW_HIT,
                "same row classifies as ROW_HIT");
        clock_event(1'b1, 2'd0, 13'd200, 1'b0, COMMAND_ACTIVE,
                    2'd1, 13'd300, "unaccepted ACTIVE while checking conflict");
        require(request_result === BANK_CLASS_ROW_CONFLICT,
                "different row classifies as ROW_CONFLICT");
        check_snapshot("unaccepted command leaves all records unchanged");

        $display("TEST: independent open rows and single-bank PRECHARGE");
        clock_event(1'b1, 2'd1, 13'd201, 1'b1, COMMAND_ACTIVE,
                    2'd1, 13'd201, "ACTIVE bank 1");
        clock_event(1'b1, 2'd2, 13'd302, 1'b1, COMMAND_ACTIVE,
                    2'd2, 13'd302, "ACTIVE bank 2");
        clock_event(1'b1, 2'd3, 13'd403, 1'b1, COMMAND_ACTIVE,
                    2'd3, 13'd403, "ACTIVE bank 3");
        for (bank = 0; bank < SDRAM_BANK_COUNT; bank = bank + 1) begin
            require(bank_active_vector[bank] === 1'b1,
                    $sformatf("bank %0d independently active", bank));
            require(
                bank_open_rows[
                    bank * SDRAM_ROW_ADDR_WIDTH +: SDRAM_ROW_ADDR_WIDTH
                ] === (100 + bank * 101),
                $sformatf("bank %0d retains independent row", bank)
            );
        end

        clock_event(1'b1, 2'd1, 13'd201, 1'b1, COMMAND_PRECHARGE,
                    2'd1, 13'h0000, "single-bank PRECHARGE bank 1");
        require(bank_active_vector === 4'b1101,
                "single-bank PRECHARGE affects only bank 1");
        require(
            bank_open_rows[
                1 * SDRAM_ROW_ADDR_WIDTH +: SDRAM_ROW_ADDR_WIDTH
            ] === '0,
            "single-bank PRECHARGE clears selected open row"
        );

        $display("TEST: unrelated accepted commands preserve all bank records");
        clock_event(1'b1, 2'd0, 13'd100, 1'b1, COMMAND_NOP,
                    2'd0, '0, "accepted NOP");
        clock_event(1'b1, 2'd0, 13'd100, 1'b1, COMMAND_READ,
                    2'd0, '0, "accepted READ");
        clock_event(1'b1, 2'd0, 13'd100, 1'b1, COMMAND_WRITE,
                    2'd0, '0, "accepted WRITE");
        clock_event(1'b1, 2'd0, 13'd100, 1'b1, COMMAND_AUTO_REFRESH,
                    2'd0, '0, "accepted AUTO REFRESH");
        clock_event(1'b1, 2'd0, 13'd100, 1'b1, COMMAND_LOAD_MODE,
                    2'd0, '0, "accepted LOAD MODE");
        clock_event(1'b1, 2'd0, 13'd100, 1'b1, COMMAND_BURST_TERM,
                    2'd0, '0, "accepted BURST TERMINATE");

        $display("TEST: PRECHARGE ALL");
        clock_event(1'b0, 2'd0, '0, 1'b1, COMMAND_PRECHARGE,
                    2'd0, 13'h0400, "PRECHARGE ALL");
        require(bank_active_vector === 4'b0000,
                "PRECHARGE ALL idles every bank");
        for (bank = 0; bank < SDRAM_BANK_COUNT; bank = bank + 1)
            require(reference_open_row[bank] === '0,
                    $sformatf("PRECHARGE ALL clears row %0d", bank));

        $display("TEST: back-to-back ACTIVE then PRECHARGE");
        clock_event(1'b1, 2'd2, 13'd777, 1'b1, COMMAND_ACTIVE,
                    2'd2, 13'd777, "back-to-back ACTIVE");
        clock_event(1'b1, 2'd2, 13'd777, 1'b1, COMMAND_PRECHARGE,
                    2'd2, 13'h0000, "back-to-back single PRECHARGE");
        require(bank_active_vector[2] === 1'b0,
                "back-to-back PRECHARGE closes active bank");

        $display("TEST: row 0 and row 8191 for every bank");
        for (bank = 0; bank < SDRAM_BANK_COUNT; bank = bank + 1) begin
            clock_event(1'b1, bank[SDRAM_BANK_ADDR_WIDTH-1:0], 13'd0,
                        1'b1, COMMAND_ACTIVE,
                        bank[SDRAM_BANK_ADDR_WIDTH-1:0], 13'd0,
                        $sformatf("bank %0d ACTIVE row 0", bank));
            require(request_result === BANK_CLASS_ROW_HIT,
                    $sformatf("bank %0d row 0 hit", bank));
            clock_event(1'b0, '0, '0, 1'b1, COMMAND_PRECHARGE,
                        bank[SDRAM_BANK_ADDR_WIDTH-1:0], 13'h0000,
                        $sformatf("bank %0d PRECHARGE after row 0", bank));
            clock_event(1'b1, bank[SDRAM_BANK_ADDR_WIDTH-1:0], 13'h1FFF,
                        1'b1, COMMAND_ACTIVE,
                        bank[SDRAM_BANK_ADDR_WIDTH-1:0], 13'h1FFF,
                        $sformatf("bank %0d ACTIVE row 8191", bank));
            require(request_result === BANK_CLASS_ROW_HIT,
                    $sformatf("bank %0d row 8191 hit", bank));
            clock_event(1'b0, '0, '0, 1'b1, COMMAND_PRECHARGE,
                        bank[SDRAM_BANK_ADDR_WIDTH-1:0], 13'h0000,
                        $sformatf("bank %0d PRECHARGE after row 8191", bank));
        end

        $display("TEST: reset while several banks are active");
        clock_event(1'b0, '0, '0, 1'b1, COMMAND_ACTIVE,
                    2'd0, 13'd123, "open bank 0 before reset");
        clock_event(1'b0, '0, '0, 1'b1, COMMAND_ACTIVE,
                    2'd2, 13'd456, "open bank 2 before reset");
        @(negedge clk);
        reset_n = 1'b0;
        command_accepted = 1'b0;
        request_valid = 1'b0;
        reset_reference();
        #1;
        check_snapshot("reset while banks active");
        repeat (2) @(posedge clk);
        @(negedge clk);
        reset_n = 1'b1;

        $display("TEST: 1000 fixed-seed randomized request/command events");
        for (random_index = 0; random_index < RANDOM_TEST_COUNT; random_index = random_index + 1) begin
            random_state = xorshift32(random_state);
            random_word = random_state;
            random_request_bank = random_word[1:0];
            random_request_row = random_word[14:2];

            random_state = xorshift32(random_state);
            random_word = random_state;
            random_command_bank = random_word[1:0];
            random_command_address = random_word[14:2];
            command_choice = random_word[18:15] % 11;
            random_accept = random_word[19];

            case (command_choice)
                0, 1, 2: random_command = COMMAND_ACTIVE;
                3, 4: random_command = COMMAND_PRECHARGE;
                5: random_command = COMMAND_NOP;
                6: random_command = COMMAND_READ;
                7: random_command = COMMAND_WRITE;
                8: random_command = COMMAND_AUTO_REFRESH;
                9: random_command = COMMAND_LOAD_MODE;
                default: random_command = COMMAND_BURST_TERM;
            endcase

            if (random_command == COMMAND_PRECHARGE)
                random_command_address[10] = random_word[20];

            if (random_word[21])
                random_accept = 1'b0;

            clock_event(
                random_word[22],
                random_request_bank,
                random_request_row,
                random_accept,
                random_command,
                random_command_bank,
                random_command_address,
                $sformatf("random event %0d", random_index)
            );
        end

        $display("PASS: SDRAM bank manager tests completed: %0d checks, %0d random events",
                 check_count, RANDOM_TEST_COUNT);
        $finish;
    end

    initial begin
        #500000;
        $display("FAIL: bank manager testbench timeout at cycle %0d", cycle_count);
        $fatal(1, "BANK_MANAGER_TEST_TIMEOUT");
    end
endmodule
