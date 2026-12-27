`timescale 1ns/1ps

import sdram_pkg::*;

module tb_phase7_3_read_datapath;

    logic clk = 1'b0;
    logic reset_n = 1'b0;
    logic dp_desc_valid = 1'b0;
    logic dp_desc_write = 1'b0;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_desc_bank = '0;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] dp_desc_column = '0;
    logic [HOST_WRITE_DATA_WIDTH-1:0] dp_desc_write_data = '0;
    logic [HOST_WRITE_STROBE_WIDTH-1:0] dp_desc_write_strobe = '0;
    logic dp_cancel = 1'b0;
    logic dp_column_fire = 1'b0;

    logic dp_desc_ready;
    logic descriptor_busy;
    logic descriptor_write;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] descriptor_bank;
    logic [SDRAM_COLUMN_ADDR_WIDTH-1:0] descriptor_column;
    logic [HOST_WRITE_DATA_WIDTH-1:0] descriptor_write_data;
    logic [HOST_WRITE_STROBE_WIDTH-1:0] descriptor_write_strobe;
    logic dp_cancel_accepted;
    logic dp_cancel_rejected;
    logic [SDRAM_DATA_WIDTH-1:0] dp_dq_out;
    logic dp_dq_oe;
    logic [SDRAM_DQM_WIDTH-1:0] dp_dqm;
    logic dp_write_burst_complete;
    logic [SDRAM_BANK_ADDR_WIDTH-1:0] dp_write_burst_bank;
    logic [HOST_READ_DATA_WIDTH-1:0] dp_read_data;
    logic dp_done;

    logic model_active = 1'b0;
    logic [1:0] model_latency = '0;
    logic [1:0] model_beat = '0;
    logic [63:0] model_payload = '0;
    integer model_accepted_reads = 0;
    integer model_duplicate_commands = 0;
    integer model_invalid_commands = 0;
    integer done_count = 0;
    integer checks = 0;

    tri [SDRAM_DATA_WIDTH-1:0] sdram_dq;
    wire [SDRAM_DATA_WIDTH-1:0] model_dq_word =
        model_payload[model_beat*SDRAM_DATA_WIDTH +: SDRAM_DATA_WIDTH];

    always #5 clk = ~clk;

    assign sdram_dq = dp_dq_oe
        ? dp_dq_out
        : {SDRAM_DATA_WIDTH{1'bz}};
    assign sdram_dq = (model_active && model_latency <= 2'd1)
        ? model_dq_word
        : {SDRAM_DATA_WIDTH{1'bz}};

    sdram_datapath_descriptor descriptor_slot (
        .clk(clk),
        .reset_n(reset_n),
        .dp_desc_valid(dp_desc_valid),
        .dp_desc_ready(dp_desc_ready),
        .dp_desc_write(dp_desc_write),
        .dp_desc_bank(dp_desc_bank),
        .dp_desc_column(dp_desc_column),
        .dp_desc_write_data(dp_desc_write_data),
        .dp_desc_write_strobe(dp_desc_write_strobe),
        .dp_busy(descriptor_busy),
        .dp_stored_write(descriptor_write),
        .dp_stored_bank(descriptor_bank),
        .dp_stored_column(descriptor_column),
        .dp_stored_write_data(descriptor_write_data),
        .dp_stored_write_strobe(descriptor_write_strobe),
        .dp_cancel(dp_cancel),
        .dp_column_fire(dp_column_fire),
        .dp_cancel_accepted(dp_cancel_accepted),
        .dp_cancel_rejected(dp_cancel_rejected),
        .release_valid(dp_done)
    );

    sdram_datapath datapath (
        .clk(clk),
        .reset_n(reset_n),
        .descriptor_busy(descriptor_busy),
        .descriptor_write(descriptor_write),
        .descriptor_bank(descriptor_bank),
        .descriptor_write_data(descriptor_write_data),
        .descriptor_write_strobe(descriptor_write_strobe),
        .dp_dq_in(sdram_dq),
        .write_command_valid(1'b0),
        .dp_column_fire(dp_column_fire),
        .dp_dq_out(dp_dq_out),
        .dp_dq_oe(dp_dq_oe),
        .dp_dqm(dp_dqm),
        .dp_write_burst_complete(dp_write_burst_complete),
        .dp_write_burst_bank(dp_write_burst_bank),
        .dp_read_data(dp_read_data),
        .dp_done(dp_done)
    );

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            model_active <= 1'b0;
            model_latency <= '0;
            model_beat <= '0;
            model_accepted_reads <= 0;
            model_duplicate_commands <= 0;
            model_invalid_commands <= 0;
            done_count <= 0;
        end else begin
            if (dp_done)
                done_count <= done_count + 1;

            if (dp_column_fire) begin
                if (!descriptor_busy || descriptor_write) begin
                    model_invalid_commands <= model_invalid_commands + 1;
                end else if (model_active) begin
                    model_duplicate_commands <=
                        model_duplicate_commands + 1;
                end else begin
                    model_active <= 1'b1;
                    model_latency <= SDRAM_CAS_LATENCY;
                    model_beat <= '0;
                    model_accepted_reads <= model_accepted_reads + 1;
                end
            end

            if (model_active) begin
                if (model_latency > 1) begin
                    model_latency <= model_latency - 1'b1;
                end else if (model_latency == 1) begin
                    model_latency <= '0;
                    model_beat <= 2'd1;
                end else if (model_beat == SDRAM_BURST_LENGTH - 1) begin
                    model_active <= 1'b0;
                    model_beat <= '0;
                end else begin
                    model_beat <= model_beat + 1'b1;
                end
            end
        end
    end

    function automatic logic dq_is_known(
        input logic [SDRAM_DATA_WIDTH-1:0] value
    );
        dq_is_known = (^value !== 1'bx);
    endfunction

    function automatic logic [63:0] seeded_payload(input logic [31:0] seed);
        logic [31:0] state;
        integer word_index;
        begin
            state = seed;
            for (word_index = 0; word_index < 2; word_index = word_index + 1) begin
                state = state ^ (state << 13);
                state = state ^ (state >> 17);
                state = state ^ (state << 5);
                seeded_payload[word_index*32 +: 32] = state;
            end
        end
    endfunction

    task automatic check(input logic condition, input string message);
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                $display("FAIL: %s", message);
                $fatal(1);
            end
        end
    endtask

    task automatic pulse_column_fire;
        begin
            @(negedge clk);
            dp_column_fire = 1'b1;
            @(posedge clk);
            #1;
            dp_column_fire = 1'b0;
        end
    endtask

    task automatic run_read(input logic [63:0] expected_data);
        integer beat;
        integer completion_count_before;
        logic [63:0] previous_data;
        begin
            completion_count_before = done_count;
            previous_data = dp_read_data;
            model_payload = expected_data;
            @(negedge clk);
            dp_desc_valid = 1'b1;
            dp_desc_write = 1'b0;
            dp_desc_bank = model_accepted_reads[1:0];
            dp_desc_column = 9'h014;
            dp_desc_write_data = '0;
            dp_desc_write_strobe = '0;
            @(posedge clk);
            #1;
            check(descriptor_busy && !descriptor_write,
                  "READ descriptor is stored before command acceptance");
            @(negedge clk);
            dp_desc_valid = 1'b0;

            repeat (2) begin
                @(posedge clk);
                #1;
                check(!model_active && !dp_done &&
                      dp_read_data === previous_data,
                      "command backpressure preserves the prior result without starting capture");
                check(!dp_dq_oe && sdram_dq === {SDRAM_DATA_WIDTH{1'bz}},
                      "controller and SDRAM release DQ before READ acceptance");
            end

            pulse_column_fire();
            check(model_active && !dp_done && dp_read_data == '0,
                  "accepted READ starts CL2 wait without early capture");
            check(!dp_dq_oe && dp_dqm == '0,
                  "READ releases controller DQ and leaves both DQM lanes unmasked");
            check(dp_read_data == '0,
                  "new accepted READ clears the prior result before capture");

            @(negedge clk);
            dp_column_fire = 1'b1;
            @(posedge clk);
            #1;
            dp_column_fire = 1'b0;
            check(!dp_done && dp_read_data == '0,
                  "no data is captured at n+1");
            check(model_duplicate_commands > 0,
                  "duplicate command attempt during CL2 is observed but not restarted");
            check(dq_is_known(sdram_dq) && sdram_dq === expected_data[15:0],
                  "model begins valid beat-0 drive after n+1");

            for (beat = 0; beat < SDRAM_BURST_LENGTH; beat = beat + 1) begin
                @(negedge clk);
                check(dq_is_known(sdram_dq) &&
                      sdram_dq === expected_data[
                          beat*SDRAM_DATA_WIDTH +: SDRAM_DATA_WIDTH],
                      "SDRAM model presents a known beat before its capture edge");
                check(!dp_dq_oe && dp_dqm == '0,
                      "controller stays released and READ DQM stays unmasked");
                @(posedge clk);
                #1;
                check(dp_read_data[
                          beat*SDRAM_DATA_WIDTH +: SDRAM_DATA_WIDTH] ===
                      expected_data[
                          beat*SDRAM_DATA_WIDTH +: SDRAM_DATA_WIDTH],
                      "captured beat matches its low-first host word lane");
                if (beat < SDRAM_BURST_LENGTH - 1)
                    check(!dp_done,
                          "completion remains low until all four beats are captured");
                else
                    check(dp_done,
                          "completion asserts after beat 3 at n+5");
            end

            check(dp_read_data === expected_data,
                  "four captured beats assemble to the expected 64-bit value");
            check(!model_active && !dp_dq_oe &&
                  sdram_dq === {SDRAM_DATA_WIDTH{1'bz}},
                  "SDRAM and controller release DQ after the final beat");
            @(posedge clk);
            #1;
            check(!dp_done && !descriptor_busy && dp_desc_ready,
                  "completion is sampled once and descriptor releases at n+6");
            check(dp_read_data === expected_data &&
                  done_count == completion_count_before + 1,
                  "read result remains stable through one completion sample");
        end
    endtask

    initial begin
        repeat (2) @(posedge clk);
        #1;
        reset_n = 1'b1;
        check(dp_desc_ready && !descriptor_busy,
              "descriptor slot is ready after quiescent reset");
        check(!dq_is_known(16'hxxxx) && !dq_is_known(16'hzzzz),
              "four-state DQ validity predicate rejects X and Z");

        pulse_column_fire();
        check(model_invalid_commands == 1 && !model_active &&
              !dp_done && !dp_dq_oe,
              "dp_column_fire without a descriptor does not start a READ");

        run_read(64'h0000_0000_0000_0000);
        run_read(64'hFFFF_FFFF_FFFF_FFFF);
        run_read(64'hAAAA_AAAA_AAAA_AAAA);
        run_read(64'h5555_5555_5555_5555);
        run_read(64'hDEF0_9ABC_5678_1234);
        run_read(seeded_payload(32'h7A31_C5E9));

        check(model_accepted_reads == 6 && done_count == 6,
              "six accepted READs produce exactly six completions");
        check(model_duplicate_commands == 6,
              "duplicate READ attempts are ignored across all six active bursts");
        check(model_invalid_commands == 1,
              "only the deliberate no-descriptor command attempt is rejected");

        $display("PASS: Phase 7.3 READ datapath tests completed: %0d checks",
                 checks);
        $finish;
    end

    initial begin
        #100000;
        $display("FAIL: Phase 7.3 READ datapath timeout");
        $fatal(1);
    end

    initial begin
        $dumpfile("sim/waveforms/phase7_3_read_datapath.vcd");
        $dumpvars(0, tb_phase7_3_read_datapath);
    end

endmodule
