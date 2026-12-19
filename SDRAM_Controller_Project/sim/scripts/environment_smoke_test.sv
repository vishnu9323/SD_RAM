`timescale 1ns/1ps

module environment_smoke_test;
    localparam integer CLOCK_PERIOD_NS = 10;

    logic clk;
    logic rst_n;
    logic [3:0] counter;

    always_ff @(posedge clk) begin
        if (!rst_n)
            counter <= 4'd0;
        else
            counter <= counter + 4'd1;
    end

    initial begin
        clk = 1'b0;
        forever #(CLOCK_PERIOD_NS / 2) clk = ~clk;
    end

    initial begin
        rst_n = 1'b0;
        repeat (2) @(posedge clk);
        #1;
        if (counter !== 4'd0) begin
            $display("FAIL: counter is not reset to zero while reset is active");
            $finish_and_return(1);
        end
        rst_n = 1'b1;

        @(posedge clk);
        #1;
        if (counter !== 4'd1) begin
            $display("FAIL: counter did not increment after reset; counter=%0d", counter);
            $finish_and_return(1);
        end

        @(posedge clk);
        #1;
        if (counter !== 4'd2) begin
            $display("FAIL: counter increment expected 2; counter=%0d", counter);
            $finish_and_return(1);
        end

        repeat (2) @(posedge clk);
        $display("PASS: reset and counter increment checks completed");
        $finish;
    end

    initial begin
        $dumpfile("environment_smoke_test.vcd");
        $dumpvars(0, environment_smoke_test);
    end

    initial begin
        #100;
        $display("FAIL: smoke test timeout");
        $finish_and_return(1);
    end
endmodule
