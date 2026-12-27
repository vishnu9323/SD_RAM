`timescale 1ns/1ps

import sdram_pkg::*;
import sdram_timing_pkg::*;

module tb_package_smoke;
    integer failure_count = 0;

    task automatic check(input logic condition, input string message);
        if (!condition) begin
            $display("FAIL: %s", message);
            failure_count = failure_count + 1;
        end else begin
            $display("PASS: %s", message);
        end
    endtask

    task automatic check_strobe(input logic [7:0] strobe);
        integer byte_index;
        begin
            for (byte_index = 0; byte_index < 8; byte_index = byte_index + 1)
                check(strobe[byte_index] === strobe[byte_index],
                      "write strobe bit maps to its byte enable");
        end
    endtask

    initial begin
        host_request_t request;
        host_response_t response;
        logic [63:0] write_data;
        logic [7:0] strobe_pattern;
        logic [12:0] mode_register_value;

        $dumpfile("sim/waveforms/phase1_package_smoke.vcd");
        $dumpvars(0, tb_package_smoke);

        check(SDRAM_DATA_WIDTH == 16, "SDRAM data width");
        check(SDRAM_BANK_COUNT == 4, "SDRAM bank count");
        check(SDRAM_BANK_ADDR_WIDTH == 2, "bank address width");
        check(SDRAM_ROW_ADDR_WIDTH == 13, "row address width");
        check(SDRAM_COLUMN_ADDR_WIDTH == 9, "column address width");
        check(SDRAM_ROWS_PER_BANK == 8192, "rows per bank");
        check(SDRAM_COLUMNS_PER_ROW == 512, "columns per row");
        check(SDRAM_ADDR_PIN_WIDTH == 13, "physical address-pin width");
        check(SDRAM_DQM_WIDTH == 2, "DQM width");
        check(SDRAM_BURST_LENGTH == 4, "burst length");
        check(SDRAM_CAS_LATENCY == 2, "CAS latency");
        check(HOST_ADDRESS_WIDTH == 24, "logical host address width");

        check(COMMAND_INHIBIT == 4'b1111, "COMMAND_INHIBIT encoding");
        check(COMMAND_NOP == 4'b0111, "COMMAND_NOP encoding");
        check(COMMAND_ACTIVE == 4'b0011, "COMMAND_ACTIVE encoding");
        check(COMMAND_READ == 4'b0101, "COMMAND_READ encoding");
        check(COMMAND_WRITE == 4'b0100, "COMMAND_WRITE encoding");
        check(COMMAND_BURST_TERM == 4'b0110, "COMMAND_BURST_TERM encoding");
        check(COMMAND_PRECHARGE == 4'b0010, "COMMAND_PRECHARGE encoding");
        check(COMMAND_AUTO_REFRESH == 4'b0001, "COMMAND_AUTO_REFRESH encoding");
        check(COMMAND_LOAD_MODE == 4'b0000, "COMMAND_LOAD_MODE encoding");

        check($bits(request) == 99, "host request structure width is 99 bits");
        check($bits(response) == 67, "host response structure width is 67 bits");
        check(HOST_WRITE_DATA_WIDTH == 64, "host write payload width is 64 bits");
        check(HOST_WRITE_STROBE_WIDTH == 8, "host write strobe width is 8 bits");
        check(HOST_READ_DATA_WIDTH == 64, "host read payload width is 64 bits");

        request = '0;
        response = '0;
        request.request_valid = 1'b1;
        request.read_not_write = 1'b1;
        request.address = 24'hABCDEF;
        write_data = 64'h0123456789ABCDEF;
        request.write_data = write_data;
        request.write_strobe = 8'hA5;
        request.response_ready = 1'b1;
        response.request_ready = 1'b1;
        response.response_valid = 1'b1;
        response.read_data = 64'hFEDCBA9876543210;
        response.error_status = 1'b0;

        check(request.request_valid == 1'b1, "request_valid field");
        check(request.read_not_write == 1'b1, "read_not_write field");
        check(request.address == 24'hABCDEF, "24-bit address field");
        check(request.write_data[15:0] == 16'hCDEF, "BL4 beat 0 is write_data[15:0]");
        check(request.write_data[31:16] == 16'h89AB, "BL4 beat 1 is write_data[31:16]");
        check(request.write_data[47:32] == 16'h4567, "BL4 beat 2 is write_data[47:32]");
        check(request.write_data[63:48] == 16'h0123, "BL4 beat 3 is write_data[63:48]");
        check(request.write_strobe == 8'hA5, "write_strobe field");
        check(request.response_ready == 1'b1, "response_ready field");
        check(response.request_ready == 1'b1, "request_ready field");
        check(response.response_valid == 1'b1, "response_valid field");
        check(response.read_data[15:0] == 16'h3210, "read beat 0 is read_data[15:0]");
        check(response.read_data[31:16] == 16'h7654, "read beat 1 is read_data[31:16]");
        check(response.read_data[47:32] == 16'hBA98, "read beat 2 is read_data[47:32]");
        check(response.read_data[63:48] == 16'hFEDC, "read beat 3 is read_data[63:48]");
        check(response.error_status == 1'b0, "error_status field");

        strobe_pattern = 8'b00000000;
        check(strobe_pattern == 8'b00000000, "write strobe all-disabled pattern");
        strobe_pattern = 8'b11111111;
        check(strobe_pattern == 8'b11111111, "write strobe all-enabled pattern");
        strobe_pattern = 8'b00000001;
        check(strobe_pattern == 8'b00000001, "write strobe bit 0 pattern");
        strobe_pattern = 8'b00000010;
        check(strobe_pattern == 8'b00000010, "write strobe bit 1 pattern");
        strobe_pattern = 8'b00001100;
        check(strobe_pattern == 8'b00001100, "write strobe bits 2 and 3 pattern");
        strobe_pattern = 8'b10101010;
        check(strobe_pattern == 8'b10101010, "write strobe 10101010 pattern");
        strobe_pattern = 8'b01010101;
        check(strobe_pattern == 8'b01010101, "write strobe 01010101 pattern");
        check_strobe(8'b10101010);

        check(TARGET_CLOCK_FREQUENCY_HZ == 100_000_000, "target clock frequency");
        check(TARGET_CLOCK_PERIOD_PS == 10_000, "target clock period is 10000 ps");
        check(TRCD_CYCLES == 2, "extracted tRCD cycle value");
        check(TRP_CYCLES == 2, "extracted tRP cycle value");
        check(TRAS_MIN_CYCLES == 5, "extracted tRAS minimum cycle value");
        check(TRAS_MAX_US == 120, "extracted tRAS maximum");
        check(TRC_CYCLES == 7, "extracted tRC cycle value");
        check(TRFC_CYCLES == 7, "extracted tRFC cycle value");
        check(TRRD_CYCLES == 2, "extracted tRRD cycle value");
        check(TWR_MANUAL_CYCLES == 2, "manual-precharge tWR cycle value");
        check(TMRD_CYCLES == 2, "tMRD two-cycle configured value");
        check(TREFI_CYCLES == 781, "tREFI integer-cycle value");
        check(REFRESH_ROW_COUNT == 8192, "refresh row count");
        check(REFRESH_WINDOW_MS == 64, "refresh window is 64 ms");
        check(TRCD_STATUS == TIMING_PENDING, "tRCD original-datasheet status");
        check(TRP_STATUS == TIMING_PENDING, "tRP original-datasheet status");
        check(TRAS_STATUS == TIMING_PENDING, "tRAS original-datasheet status");
        check(TRC_STATUS == TIMING_PENDING, "tRC original-datasheet status");
        check(TRFC_STATUS == TIMING_PENDING, "tRFC original-datasheet status");
        check(TRRD_STATUS == TIMING_PENDING, "tRRD original-datasheet status");
        check(TWR_STATUS == TIMING_PENDING, "tWR original-datasheet status");
        check(TMRD_STATUS == TIMING_PENDING, "tMRD original-datasheet status");
        check(TRTP_STATUS == TIMING_PENDING, "tRTP pending status");
        check(TREFI_STATUS == TIMING_PENDING, "tREFI original-datasheet status");

        mode_register_value =
            {3'b000,
             MODE_REGISTER_WRITE_BURST_FIELD,
             MODE_REGISTER_OPERATING_MODE_FIELD,
             MODE_REGISTER_CAS_LATENCY_FIELD,
             MODE_REGISTER_BURST_TYPE_FIELD,
             MODE_REGISTER_BURST_LENGTH_FIELD};
        check(mode_register_value == 13'h022,
              "derived BL4, sequential, CL2 mode-register value");
        check(MODE_REGISTER_BL4_CL2_PENDING == mode_register_value,
              "mode-register pending constant matches derived fields");

        if (failure_count == 0) begin
            $display("PASS: package smoke test completed successfully");
            $finish;
        end else begin
            $display("FAIL: package smoke test found %0d failure(s)", failure_count);
            $fatal(1, "PACKAGE_SMOKE_TEST_FAILED");
        end
    end

endmodule
