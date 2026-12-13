`timescale 1ns/1ps

// NOVA-8 data RAM: 256 x 8
// Synchronous write, synchronous read with a read enable, one shared address.
// No reset (like a real SRAM), so contents are X until written.
//
// Eco: the read used to be combinational (r_data = mem[addr]), which can
// only be built from flip-flops and a big read mux. With a clocked read the
// same code maps to a real RAM block (SRAM macro, FPGA block RAM), and
// r_data only changes when r_en is 1, so it replaces the old mdr register.
// If r_en and w_en are both 1 for the same address, r_data gets the OLD
// value (the CPU never does this, LD and ST are separate instructions).

module data_ram (
    input  wire       clk,
    input  wire       w_en,
    input  wire       r_en,
    input  wire [7:0] addr,
    input  wire [7:0] w_data,
    output reg  [7:0] r_data
);

    reg [7:0] mem [0:255];

    always @(posedge clk) begin
        if (w_en)
            mem[addr] <= w_data;
        if (r_en)
            r_data <= mem[addr];
    end

endmodule
