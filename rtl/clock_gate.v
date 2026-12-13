`timescale 1ns/1ps

// NOVA-8 Eco clock gate
//
// gclk = clk while en is 1, held low while en is 0.
// en is sampled on the falling edge of clk (a flip-flop, not a latch), so
// en_q can only change while clk is low and gclk can't glitch: every gclk
// pulse is a full clk high phase.
//
// Timing: en has to be 1 at the falling edge BEFORE the rising edge that
// should get through. In NOVA-8 the enables come from the state register
// (rising edge), so they are stable half a cycle before that falling edge.
//
// This is the simulation-friendly version. A real chip would use the
// library's integrated clock gating cell (latch + AND) instead.

module clock_gate (
    input  wire clk,
    input  wire en,
    output wire gclk
);

    reg en_q;

    always @(negedge clk)
        en_q <= en;

    assign gclk = clk & en_q;

endmodule
