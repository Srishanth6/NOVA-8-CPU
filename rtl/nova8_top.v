`timescale 1ns/1ps

// NOVA-8 top level: connects the datapath and the control unit.
//
// Datapath:
//   ROM[PC] -> IR -> fields (opcode, rd, rs, imm8)
//   reg file port A = rd, port B = rs
//   ALU a = R[rd], b = R[rs] or imm8 (LDI)
//   EXECUTE latches the ALU result in alu_out (and the flags for ALU ops)
//   DECODE  LD/ST copy imm8 into mar (memory address register)
//   MEMORY  uses mar as the RAM address: LD does a clocked RAM read
//           (r_data is ready in WRITEBACK), ST writes R[rd] to RAM
//
// Eco: the RAM address comes from mar instead of straight from imm8, so the
// big 256:1 RAM read mux only switches for LD/ST and not on every new
// instruction (JMP targets, LDI values etc. used to wiggle it).
//
// Eco clock gating (rtl/clock_gate.v):
//   gclk_core  clocks every register except the RAM. It stops in HALT,
//              so a halted CPU gets no clock edges at all. rst opens the
//              gate again (reset is synchronous, so it needs edges).
//   gclk_ram   clocks the RAM, only in the MEMORY cycle of a ST (write)
//              or a LD (clocked read), mem_we / mdr_load are 1 for that
//              whole cycle.
//
// Eco: the RAM read is clocked, and the RAM output register takes the
// place of mdr. mdr_load is used as the RAM read enable.
// Leaving HALT: hold rst for at least 2 clocks, because the gate only
// looks at rst on a falling edge.
//   gclk_opr   clocks the ALU operand registers opa/opb/opc, only in DECODE
//              of MOV/LDI/ALU ops (opr_load) or in reset.
//
// Eco operand isolation: the ALU works on opa/opb/opc instead of the live
// register file outputs, so it only switches for MOV/LDI/ALU instructions.
// Before, every register write and every new instruction (LD, ST, JMP...)
// also went through the ALU logic for nothing. No cycle change: the
// operands are loaded at the end of DECODE and used in EXECUTE as before.
//   WRITEBACK writes alu_out or the RAM r_data into rd
//   JMP / BR load imm8 into the PC
//
// The RAM write bus is brought out as outputs so synthesis can't
// optimise the datapath away.

module nova8_top #(
    parameter PROG_FILE = "programs/program.hex"
) (
    input  wire       clk,
    input  wire       rst,
    output wire       halted,
    output wire [7:0] pc_out,
    output wire       ram_we,
    output wire [7:0] ram_addr,
    output wire [7:0] ram_wdata
);

    // control signals
    wire [2:0] state;
    wire       ir_load, pc_inc, pc_load, reg_we, flags_we;
    wire       alu_load, mem_we, mdr_load, mar_load, opr_load, alu_b_sel, wb_sel;

    // datapath wires
    wire [15:0] rom_data;
    wire [15:0] ir_out;
    wire [3:0]  opcode;
    wire [1:0]  rd, rs;
    wire [7:0]  imm8;
    wire [7:0]  rd_val, rs_val;
    wire [7:0]  alu_b, alu_result;
    wire [3:0]  alu_flags;
    wire [7:0]  ram_rdata;
    wire [7:0]  wb_data;

    // gated clocks
    wire        gclk_core, gclk_ram, gclk_opr;
    wire        core_en = ~halted | rst;
    wire        ram_en  = mem_we | mdr_load;
    wire        opr_en  = opr_load | rst;

    // small internal registers
    reg  [3:0]  flags;    // {Z, C, N, V}
    reg  [7:0]  alu_out;  // ALU result, held for WRITEBACK
    reg  [7:0]  mar;      // memory address register, loaded in DECODE of LD/ST
    reg  [7:0]  opa, opb; // ALU operands, loaded in DECODE of MOV/LDI/ALU
    reg  [3:0]  opc;      // ALU op, same time

    clock_gate u_cg_core (
        .clk  (clk),
        .en   (core_en),
        .gclk (gclk_core)
    );

    clock_gate u_cg_ram (
        .clk  (clk),
        .en   (ram_en),
        .gclk (gclk_ram)
    );

    clock_gate u_cg_opr (
        .clk  (clk),
        .en   (opr_en),
        .gclk (gclk_opr)
    );

    pc u_pc (
        .clk     (gclk_core),
        .rst     (rst),
        .pc_load (pc_load),
        .pc_inc  (pc_inc),
        .pc_in   (imm8),
        .pc_out  (pc_out)
    );

    instr_rom #(.INIT_FILE(PROG_FILE)) u_rom (
        .addr (pc_out),
        .data (rom_data)
    );

    ir u_ir (
        .clk     (gclk_core),
        .rst     (rst),
        .ir_load (ir_load),
        .ir_in   (rom_data),
        .ir_out  (ir_out),
        .opcode  (opcode),
        .rd      (rd),
        .rs      (rs),
        .imm8    (imm8)
    );

    control_unit u_ctrl (
        .clk       (gclk_core),
        .rst       (rst),
        .opcode    (opcode),
        .cond      (rs),
        .flags     (flags),
        .state     (state),
        .ir_load   (ir_load),
        .pc_inc    (pc_inc),
        .pc_load   (pc_load),
        .reg_we    (reg_we),
        .flags_we  (flags_we),
        .alu_load  (alu_load),
        .mem_we    (mem_we),
        .mdr_load  (mdr_load),
        .mar_load  (mar_load),
        .opr_load  (opr_load),
        .alu_b_sel (alu_b_sel),
        .wb_sel    (wb_sel),
        .halted    (halted)
    );

    reg_file u_rf (
        .clk    (gclk_core),
        .rst    (rst),
        .w_en   (reg_we),
        .w_addr (rd),
        .w_data (wb_data),
        .addr_a (rd),
        .data_a (rd_val),
        .addr_b (rs),
        .data_b (rs_val)
    );

    assign alu_b = alu_b_sel ? imm8 : rs_val;

    alu u_alu (
        .alu_op    (opc),
        .a         (opa),
        .b         (opb),
        .flags_in  (flags),
        .result    (alu_result),
        .flags_out (alu_flags)
    );

    data_ram u_ram (
        .clk    (gclk_ram),
        .w_en   (mem_we),
        .r_en   (mdr_load),
        .addr   (mar),
        .w_data (rd_val),
        .r_data (ram_rdata)
    );

    always @(posedge gclk_core) begin
        if (rst) begin
            flags   <= 4'b0000;
            alu_out <= 8'h00;
            mar     <= 8'h00;
        end else begin
            if (flags_we) flags   <= alu_flags;
            if (alu_load) alu_out <= alu_result;
            if (mar_load) mar     <= imm8;
        end
    end

    // ALU operand registers, on their own gated clock (opr_load or rst)
    always @(posedge gclk_opr) begin
        if (rst) begin
            opa <= 8'h00;
            opb <= 8'h00;
            opc <= 4'h0;
        end else begin
            opa <= rd_val;
            opb <= alu_b;
            opc <= opcode;
        end
    end

    assign wb_data = wb_sel ? ram_rdata : alu_out;

    assign ram_we    = mem_we;
    assign ram_addr  = mar;
    assign ram_wdata = rd_val;

endmodule
