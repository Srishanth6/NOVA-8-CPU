`timescale 1ns/1ps

// Self-checking testbench for clock_gate.v
//
// Checks:
//   - en = 1: every clk rising edge gets through
//   - en = 0: no gclk edges at all
//   - en is only picked up at a falling edge (one-half-cycle setup)
//   - no glitches: gclk is never 1 while clk is 0, and every gclk rising
//     edge happens at the same time as a clk rising edge, even when en
//     changes in the middle of the high phase

module tb_clock_gate;

    reg  clk = 0;
    reg  en  = 0;
    wire gclk;

    integer pass_count = 0;
    integer fail_count = 0;
    integer gedges     = 0;
    integer glitches   = 0;
    time    t_clk_rise = 0;

    clock_gate dut (
        .clk  (clk),
        .en   (en),
        .gclk (gclk)
    );

    always #5 clk = ~clk;

    always @(posedge clk) t_clk_rise = $time;

    // count gclk edges and catch glitches
    always @(posedge gclk) begin
        gedges = gedges + 1;
        if ($time != t_clk_rise)
            glitches = glitches + 1;
    end
    // gclk follows clk through an assign, so look 1 ns after each
    // falling edge: gclk must be low again by then
    always @(posedge gclk)
        if (clk !== 1'b1)
            glitches = glitches + 1;
    always @(negedge clk)
        #1 if (gclk !== 1'b0)
            glitches = glitches + 1;

    task check_int;
        input integer    actual;
        input integer    expected;
        input [8*32-1:0] name;
        begin
            if (actual == expected) begin
                pass_count = pass_count + 1;
                $display("PASS  %0s : %0d", name, actual);
            end else begin
                fail_count = fail_count + 1;
                $display("FAIL  %0s : %0d (exp %0d)", name, actual, expected);
            end
        end
    endtask

    initial begin
        $dumpfile("sim/tb_clock_gate.vcd");
        $dumpvars(0, tb_clock_gate);

        // en = 0 from the start: nothing gets through
        @(negedge clk);
        @(negedge clk);
        gedges = 0;
        repeat (5) @(negedge clk);
        check_int(gedges, 0, "en=0, 5 cycles, gclk edges");

        // en = 1, set just after a falling edge: it is only sampled at the
        // NEXT falling edge, so the first rising edge is still blocked
        gedges = 0;
        #1 en = 1;
        @(posedge clk); #1;
        check_int(gedges, 0, "en set after negedge: 1st edge");
        @(posedge clk); #1;
        check_int(gedges, 1, "en set after negedge: 2nd edge");

        // en = 1 steady: every edge gets through
        @(negedge clk);
        gedges = 0;
        repeat (8) @(negedge clk);
        check_int(gedges, 8, "en=1, 8 cycles, gclk edges");

        // en goes to 0 in the middle of the high phase: the current pulse
        // finishes normally, the next rising edge is blocked
        @(posedge clk);
        #1 gedges = 0;
        #1 en = 0;
        @(negedge clk); #1;
        check_int(gclk, 0, "gclk low after negedge");
        repeat (4) @(negedge clk);
        check_int(gedges, 0, "en=0 mid-high, next 4 edges");

        // en back to 1 in the middle of the high phase: no short pulse,
        // gclk starts at the next rising edge
        @(posedge clk);
        #1 gedges = 0;
        #1 en = 1;
        #1;
        check_int(gclk, 0, "no pulse when en rises mid-high");
        @(posedge clk); #1;
        check_int(gedges, 1, "en=1 mid-high, next edge passes");

        // a one-cycle enable (like mem_we for one MEMORY cycle)
        @(negedge clk);
        en = 0;
        @(negedge clk);
        gedges = 0;
        #1 en = 0;
        @(posedge clk);
        #1 en = 1;
        @(negedge clk);
        #1 en = 0;
        repeat (3) @(negedge clk);
        check_int(gedges, 1, "one-cycle enable, gclk edges");

        check_int(glitches, 0, "glitches");

        $display("------------------------------------------");
        $display("SUMMARY tb_clock_gate: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count == 0)
            $display("RESULT: ALL TESTS PASSED");
        else
            $display("RESULT: SOME TESTS FAILED");
        $finish;
    end

endmodule
