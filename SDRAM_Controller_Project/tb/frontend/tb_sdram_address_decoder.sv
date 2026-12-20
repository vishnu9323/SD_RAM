`timescale 1ns/1ps

import sdram_pkg::*;

module tb_sdram_address_decoder;
    logic address_valid;
    logic [HOST_ADDRESS_WIDTH-1:0] logical_address;
    logic decode_valid;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] bank_address;
    logic [SDRAM_ROW_ADDR_WIDTH-1:0] row_address;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] column_address;

    integer test_count;
    integer random_index;
    logic [31:0] random_state;

    sdram_address_decoder dut (
        .address_valid(address_valid),
        .logical_address(logical_address),
        .decode_valid(decode_valid),
        .bank_address(bank_address),
        .row_address(row_address),
        .column_address(column_address)
    );

    function automatic logic [HOST_ADDRESS_WIDTH-1:0] make_address(
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] bank,
        input logic [SDRAM_ROW_ADDR_WIDTH-1:0] row,
        input logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] column
    );
        make_address = {bank, row, column};
    endfunction

    task automatic check_decode(
        input logic valid,
        input logic [HOST_ADDRESS_WIDTH-1:0] address_value,
        input logic [SDRAM_BANK_ADDR_WIDTH-1:0] expected_bank,
        input logic [SDRAM_ROW_ADDR_WIDTH-1:0] expected_row,
        input logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] expected_column,
        input string test_name
    );
        begin
            address_valid = valid;
            logical_address = address_value;
            #1;
            test_count = test_count + 1;

            if (decode_valid !== valid)
                $fatal(1, "FAIL: %s: decode_valid mismatch", test_name);

            if (!valid) begin
                if (bank_address !== '0 ||
                    row_address !== '0 ||
                    column_address !== '0)
                    $fatal(1, "FAIL: %s: invalid input outputs must be zero", test_name);
            end else begin
                if (bank_address !== expected_bank ||
                    row_address !== expected_row ||
                    column_address !== expected_column)
                    $fatal(
                        1,
                        "FAIL: %s: got bank=%h row=%h column=%h expected bank=%h row=%h column=%h",
                        test_name,
                        bank_address,
                        row_address,
                        column_address,
                        expected_bank,
                        expected_row,
                        expected_column
                    );

                if (bank_address !== address_value[23:22] ||
                    row_address !== address_value[21:9] ||
                    column_address !== address_value[8:0])
                    $fatal(1, "FAIL: %s: independent slice reference mismatch", test_name);
            end
        end
    endtask

    function automatic logic [31:0] next_random(input logic [31:0] value);
        logic [31:0] shifted;
        begin
            shifted = value ^ (value << 13);
            shifted = shifted ^ (shifted >> 17);
            next_random = shifted ^ (shifted << 5);
        end
    endfunction

    initial begin
        integer bank_index;
        integer row_index;
        integer column_index;
        logic [HOST_ADDRESS_WIDTH-1:0] random_address;

        $dumpfile("sim/waveforms/phase3_address_decoder.vcd");
        $dumpvars(0, tb_sdram_address_decoder);

        address_valid = 1'b0;
        logical_address = '0;
        test_count = 0;
        random_state = 32'h6D2B79F5;

        check_decode(
            1'b1,
            make_address('0, '0, '0),
            '0, '0, '0,
            "zero address"
        );

        for (bank_index = 0; bank_index < SDRAM_BANK_COUNT; bank_index = bank_index + 1) begin
            check_decode(
                1'b1,
                make_address(bank_index[SDRAM_BANK_ADDR_WIDTH-1:0], 13'h0123, 9'h055),
                bank_index[SDRAM_BANK_ADDR_WIDTH-1:0],
                13'h0123,
                9'h055,
                $sformatf("bank value %0d", bank_index)
            );
        end

        check_decode(1'b1, make_address(2'b10, 13'd0, 9'h155),
                     2'b10, 13'd0, 9'h155, "row zero");
        check_decode(1'b1, make_address(2'b10, 13'd1, 9'h155),
                     2'b10, 13'd1, 9'h155, "row one");
        check_decode(1'b1, make_address(2'b10, 13'd8191, 9'h155),
                     2'b10, 13'd8191, 9'h155, "maximum row");
        check_decode(1'b1, make_address(2'b10, 13'h1555, 9'h155),
                     2'b10, 13'h1555, 9'h155, "alternating row 0x1555");
        check_decode(1'b1, make_address(2'b10, 13'h0AAA, 9'h155),
                     2'b10, 13'h0AAA, 9'h155, "alternating row 0x0AAA");
        check_decode(1'b1, make_address(2'b10, 13'h1000, 9'h155),
                     2'b10, 13'h1000, 9'h155, "middle row pattern");

        check_decode(1'b1, make_address(2'b01, 13'h1234, 9'd0),
                     2'b01, 13'h1234, 9'd0, "column zero");
        check_decode(1'b1, make_address(2'b01, 13'h1234, 9'd1),
                     2'b01, 13'h1234, 9'd1, "column one");
        check_decode(1'b1, make_address(2'b01, 13'h1234, 9'd511),
                     2'b01, 13'h1234, 9'd511, "maximum column");
        check_decode(1'b1, make_address(2'b01, 13'h1234, 9'h155),
                     2'b01, 13'h1234, 9'h155, "alternating column 0x155");
        check_decode(1'b1, make_address(2'b01, 13'h1234, 9'h0AA),
                     2'b01, 13'h1234, 9'h0AA, "alternating column 0x0AA");
        check_decode(1'b1, make_address(2'b01, 13'h1234, 9'h100),
                     2'b01, 13'h1234, 9'h100, "middle column pattern");

        check_decode(1'b1, make_address(2'b00, 13'h0001, 9'h001),
                     2'b00, 13'h0001, 9'h001, "mixed address 0");
        check_decode(1'b1, make_address(2'b01, 13'h1234, 9'h1AB),
                     2'b01, 13'h1234, 9'h1AB, "mixed address 1");
        check_decode(1'b1, make_address(2'b10, 13'h1ABC, 9'h0F0),
                     2'b10, 13'h1ABC, 9'h0F0, "mixed address 2");
        check_decode(1'b1, make_address(2'b11, 13'h1FFF, 9'h1FF),
                     2'b11, 13'h1FFF, 9'h1FF, "mixed address 3");

        check_decode(1'b0, make_address(2'b11, 13'h1FFF, 9'h1FF),
                     '0, '0, '0, "address_valid low");
        check_decode(1'b1, make_address(2'b11, 13'h1FFF, 9'h1FF),
                     2'b11, 13'h1FFF, 9'h1FF, "address_valid high");

        for (bank_index = 0; bank_index < SDRAM_BANK_COUNT; bank_index = bank_index + 1) begin
            for (row_index = 0; row_index < 2; row_index = row_index + 1) begin
                for (column_index = 0; column_index < 2; column_index = column_index + 1) begin
                    check_decode(
                        1'b1,
                        make_address(
                            bank_index[SDRAM_BANK_ADDR_WIDTH-1:0],
                            row_index ? 13'h1FFF : 13'h0000,
                            column_index ? 9'h1FF : 9'h000
                        ),
                        bank_index[SDRAM_BANK_ADDR_WIDTH-1:0],
                        row_index ? 13'h1FFF : 13'h0000,
                        column_index ? 9'h1FF : 9'h000,
                        $sformatf("boundary bank=%0d row_sel=%0d col_sel=%0d",
                                  bank_index, row_index, column_index)
                    );
                end
            end
        end

        // Back-to-back updates: no clock exists in the DUT interface.
        check_decode(1'b1, make_address(2'b00, 13'h0000, 9'h000),
                     2'b00, 13'h0000, 9'h000, "back-to-back address A");
        check_decode(1'b1, make_address(2'b11, 13'h1FFF, 9'h1FF),
                     2'b11, 13'h1FFF, 9'h1FF, "back-to-back address B");
        check_decode(1'b1, make_address(2'b01, 13'h0AAA, 9'h155),
                     2'b01, 13'h0AAA, 9'h155, "back-to-back address C");

        for (random_index = 0; random_index < 1000; random_index = random_index + 1) begin
            random_state = next_random(random_state);
            random_address = random_state[HOST_ADDRESS_WIDTH-1:0];
            check_decode(
                1'b1,
                random_address,
                random_address[23:22],
                random_address[21:9],
                random_address[8:0],
                $sformatf("fixed-seed random address %0d", random_index)
            );
        end

        $display("PASS: SDRAM address decoder tests completed (%0d checks)", test_count);
        $finish;
    end
endmodule
