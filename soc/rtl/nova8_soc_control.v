`timescale 1ns/1ps

// NOVA-8 SoC control unit (multi-cycle FSM with synchronous memory wait state
// and maskable interrupt support).
//
// Identical to rtl/control_unit.v for all standalone instructions, plus:
//   - S_MEMORY holds while mem_wait is high (for multi-cycle AXI4-Lite MMIO)
//   - S_FETCH checks (irq && ie): if asserted, takes the interrupt on an
//     instruction boundary instead of fetching, saving PC/flags and vectoring
//     to IRQ_VECTOR while clearing IE (prevents nested glitches).
//   - Opcode 0x0 sub-opcodes (sys_op = imm8[1:0] when imm8[7:2]==0):
//       2'd0: NOP  (0x0000, backward compatible)
//       2'd1: EI   (0x0001, enable interrupts)
//       2'd2: DI   (0x0002, disable interrupts)
//       2'd3: RETI (0x0003, restore PC from epc, flags from eflags, set IE=1)

module nova8_soc_control (
    input  wire       clk,
    input  wire       rst,
    input  wire [3:0] opcode,
    input  wire [1:0] cond,      // rs field, used as branch condition
    input  wire [1:0] sys_op,    // OP_NOP sub-opcode (0=NOP, 1=EI, 2=DI, 3=RETI)
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [3:0] flags,     // {Z, C, N, V}
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire       mem_wait,  // 1 = stall in S_MEMORY until MMIO completes
    input  wire       irq,       // level-sensitive external interrupt request
    input  wire       ie,        // current interrupt-enable state

    output reg  [2:0] state,

    output reg        ir_load,
    output reg        pc_inc,
    output reg        pc_load,
    output reg        reg_we,
    output reg        flags_we,
    output reg        alu_load,
    output reg        mem_we,
    output reg        mdr_load,
    output reg        mar_load,
    output reg        opr_load,

    output reg        irq_take,
    output reg        ie_set,
    output reg        ie_clr,
    output reg        reti_exec,

    output wire       alu_b_sel,
    output wire       wb_sel,
    output wire       halted
);

    localparam S_FETCH     = 3'd0;
    localparam S_DECODE    = 3'd1;
    localparam S_EXECUTE   = 3'd2;
    localparam S_MEMORY    = 3'd3;
    localparam S_WRITEBACK = 3'd4;
    localparam S_HALT      = 3'd5;

    localparam OP_NOP = 4'h0;
    localparam OP_MOV = 4'h1;
    localparam OP_LDI = 4'h2;
    localparam OP_ADD = 4'h3;
    localparam OP_SHR = 4'hA;
    localparam OP_LD  = 4'hB;
    localparam OP_ST  = 4'hC;
    localparam OP_JMP = 4'hD;
    localparam OP_BR  = 4'hE;
    localparam OP_HLT = 4'hF;

    localparam SYS_EI   = 2'd1;
    localparam SYS_DI   = 2'd2;
    localparam SYS_RETI = 2'd3;

    wire is_alu    = (opcode >= OP_ADD) && (opcode <= OP_SHR);
    wire is_reg_op = is_alu || (opcode == OP_MOV) || (opcode == OP_LDI);
    wire take_irq_now = irq && ie;

    reg branch_taken;
    always @(*) begin
        case (cond)
            2'b00:   branch_taken = flags[3];
            2'b01:   branch_taken = flags[2];
            2'b10:   branch_taken = flags[1];
            default: branch_taken = ~flags[3];
        endcase
    end

    reg [2:0] next_state;
    always @(posedge clk) begin
        if (rst)
            state <= S_FETCH;
        else
            state <= next_state;
    end

    always @(*) begin
        case (state)
            S_FETCH:  next_state = take_irq_now ? S_FETCH : S_DECODE;
            S_DECODE: begin
                case (opcode)
                    OP_NOP:       next_state = S_FETCH;
                    OP_HLT:       next_state = S_HALT;
                    OP_LD, OP_ST: next_state = S_MEMORY;
                    default:      next_state = S_EXECUTE;
                endcase
            end
            S_EXECUTE:   next_state = is_reg_op ? S_WRITEBACK : S_FETCH;
            S_MEMORY: begin
                if (mem_wait)
                    next_state = S_MEMORY;
                else
                    next_state = (opcode == OP_LD) ? S_WRITEBACK : S_FETCH;
            end
            S_WRITEBACK: next_state = S_FETCH;
            S_HALT:      next_state = S_HALT;
            default:     next_state = S_FETCH;
        endcase
    end

    always @(*) begin
        ir_load   = 1'b0;
        pc_inc    = 1'b0;
        pc_load   = 1'b0;
        reg_we    = 1'b0;
        flags_we  = 1'b0;
        alu_load  = 1'b0;
        mem_we    = 1'b0;
        mdr_load  = 1'b0;
        mar_load  = 1'b0;
        opr_load  = 1'b0;
        irq_take  = 1'b0;
        ie_set    = 1'b0;
        ie_clr    = 1'b0;
        reti_exec = 1'b0;

        case (state)
            S_FETCH: begin
                if (take_irq_now) begin
                    irq_take = 1'b1;
                    pc_load  = 1'b1;
                end else begin
                    ir_load = 1'b1;
                    pc_inc  = 1'b1;
                end
            end
            S_DECODE: begin
                mar_load = (opcode == OP_LD) || (opcode == OP_ST);
                opr_load = is_reg_op;
                if (opcode == OP_NOP) begin
                    ie_set    = (sys_op == SYS_EI);
                    ie_clr    = (sys_op == SYS_DI);
                    reti_exec = (sys_op == SYS_RETI);
                    pc_load   = (sys_op == SYS_RETI);
                end
            end
            S_EXECUTE: begin
                alu_load = is_reg_op;
                flags_we = is_alu;
                pc_load  = (opcode == OP_JMP) || ((opcode == OP_BR) && branch_taken);
            end
            S_MEMORY: begin
                mdr_load = (opcode == OP_LD);
                mem_we   = (opcode == OP_ST);
            end
            S_WRITEBACK: reg_we = 1'b1;
            default: ;
        endcase
    end

    assign alu_b_sel = (opcode == OP_LDI);
    assign wb_sel    = (opcode == OP_LD);
    assign halted    = (state == S_HALT);

endmodule
