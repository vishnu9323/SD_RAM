`timescale 1ns/1ps

module tb_sdram_command_approval_policy;
    logic reset_n;
    logic initialization_done;
    logic [3:0] scheduler_state;
    logic host_timing_approved;
    logic refresh_timing_approved;
    logic maintenance_timing_approved;

    integer check_count = 0;
    integer state_index;
    integer reset_index;
    integer init_index;
    integer random_index;
    logic [15:0] lfsr;
    logic expected_host;
    logic expected_refresh;
    logic expected_maintenance;

    sdram_command_approval_policy dut (
        .reset_n(reset_n),
        .initialization_done(initialization_done),
        .scheduler_state(scheduler_state),
        .host_timing_approved(host_timing_approved),
        .refresh_timing_approved(refresh_timing_approved),
        .maintenance_timing_approved(maintenance_timing_approved)
    );

    task automatic check(input logic condition, input string message);
        begin
            check_count = check_count + 1;
            if (!condition) begin
                $display("FAIL: %s state=%0d reset_n=%b init_done=%b", message,
                         scheduler_state, reset_n, initialization_done);
                $fatal(1);
            end
        end
    endtask

    task automatic check_policy;
        begin
            expected_host = 1'b0;
            expected_refresh = 1'b0;
            expected_maintenance = 1'b0;
            if (reset_n && initialization_done) begin
                if ((scheduler_state == 4'd0) ||
                    ((scheduler_state >= 4'd2) && (scheduler_state <= 4'd8)))
                    expected_host = 1'b1;
                else if ((scheduler_state == 4'd9) ||
                         (scheduler_state == 4'd10) ||
                         (scheduler_state == 4'd14))
                    expected_maintenance = 1'b1;
                else if (scheduler_state == 4'd12)
                    expected_refresh = 1'b1;
            end

            #1;
            check(host_timing_approved == expected_host,
                  "host grant must match reset/init/state policy");
            check(refresh_timing_approved == expected_refresh,
                  "refresh grant must match reset/init/state policy");
            check(maintenance_timing_approved == expected_maintenance,
                  "maintenance grant must match reset/init/state policy");
            check((host_timing_approved + refresh_timing_approved +
                   maintenance_timing_approved) <= 1,
                  "approval classes must be mutually exclusive");
        end
    endtask

    initial begin
        reset_n = 1'b0;
        initialization_done = 1'b0;
        scheduler_state = 4'd0;

        for (reset_index = 0; reset_index < 2; reset_index = reset_index + 1) begin
            for (init_index = 0; init_index < 2; init_index = init_index + 1) begin
                reset_n = reset_index[0];
                initialization_done = init_index[0];
                for (state_index = 0; state_index < 16; state_index = state_index + 1) begin
                    scheduler_state = state_index[3:0];
                    check_policy();
                end
            end
        end

        lfsr = 16'hA6D3;
        reset_n = 1'b1;
        initialization_done = 1'b1;
        for (random_index = 0; random_index < 256; random_index = random_index + 1) begin
            lfsr = {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
            scheduler_state = lfsr[3:0];
            reset_n = lfsr[4];
            initialization_done = lfsr[5];
            check_policy();
        end

        $display("PASS: Phase 6.6 approval policy tests completed: %0d checks, 256 randomized states",
                 check_count);
        $finish;
    end

    initial begin
        $dumpfile("sim/waveforms/phase6_6_approval_policy.vcd");
        $dumpvars(0, tb_sdram_command_approval_policy);
    end
endmodule
