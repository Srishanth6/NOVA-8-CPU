`timescale 1ns/1ps

// nova8_soc_core.v
// SoC-ready NOVA-8 CPU core reusing the exact standalone datapath modules
// (pc, instr_rom, ir, reg_file, alu, data_ram, clock_gate) with:
//   - Split address map:
//       0x00..0xBF -> local 256x8 Data RAM (single-cycle, identical to nova8_top)
//       0xC0..0xFF -> external MMIO bus (multi-cycle wait state via mmio_ready)
//   - Maskable interrupt support:
//       irq input sampled at S_FETCH when IE=1; saves PC -> epc and flags -> eflags,
//       clears IE, vectors to IRQ_VECTOR (default 0x80); RETI restores PC/flags/IE.

module nova8_soc_core #(
    parameter       PROG_FILE  = "soc/programs/soc_echo.hex",
    parameter [7:0] IRQ_VECTOR = 8'h80
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       irq,

    // External MMIO bus (0xC0..0xFF -> mmio_addr = cpu_addr[5:0])
    output wire       mmio_req,
    output wire       mmio_we,
    output wire [5:0] mmio_addr,
    output wire [7:0] mmio_wdata,
    input  wire [7:0] mmio_rdata,
    input  wire       mmio_ready,

    // Status & RAM observation ports
    output wire       halted,
    output wire [7:0] pc_out,
    output wire       ram_we,
    output wire [7:0] ram_addr,
    output wire [7:0] ram_wdata
);

    /* verilator lint_off UNUSEDSIGNAL */
    wire [2:0] state;
    /* verilator lint_on UNUSEDSIGNAL */
    wire       ir_load, pc_inc, pc_load, reg_we, flags_we;
    wire       alu_load, mem_we, mdr_load, mar_load, opr_load, alu_b_sel, wb_sel;
    wire       irq_take, ie_set, ie_clr, reti_exec;

    wire [15:0] rom_data;
    /* verilator lint_off UNUSEDSIGNAL */
    wire [15:0] ir_out;
    /* verilator lint_on UNUSEDSIGNAL */
    wire [3:0]  opcode;
    wire [1:0]  rd, rs;
    wire [7:0]  imm8;
    wire [7:0]  rd_val, rs_val;
    wire [7:0]  alu_b, alu_result;
    wire [3:0]  alu_flags;
    wire [7:0]  ram_rdata;
    wire [7:0]  wb_data;

    reg  [3:0]  flags;
    reg  [7:0]  alu_out;
    reg  [7:0]  mar;
    reg  [7:0]  opa, opb;
    reg  [3:0]  opc;

    // Interrupt state registers
    reg         ie;
    reg  [7:0]  epc;
    reg  [3:0]  eflags;

    // Sub-opcode for OP_NOP (only valid when upper 6 bits of imm8 are 0)
    wire [1:0] sys_op = (imm8[7:2] == 6'b000000) ? imm8[1:0] : 2'b00;

    // PC load source mux: interrupt vector > RETI return PC > JMP/BR target
    wire [7:0] pc_in = irq_take  ? IRQ_VECTOR :
                       reti_exec ? epc        :
                                   imm8;

    // Address decode: 0xC0..0xFF goes to MMIO, 0x00..0xBF goes to Data RAM
    wire is_mmio    = (mar[7:6] == 2'b11);
    wire ram_we_int = mem_we   && !is_mmio;
    wire ram_re_int = mdr_load && !is_mmio;
    wire mem_wait   = (mem_we || mdr_load) && is_mmio && !mmio_ready;

    assign mmio_req   = (mem_we || mdr_load) && is_mmio;
    assign mmio_we    = mem_we;
    assign mmio_addr  = mar[5:0];
    assign mmio_wdata = rd_val;

    // Eco clock gating preserved for core, RAM, and ALU operand registers
    wire gclk_core, gclk_ram, gclk_opr;
    wire core_en = ~halted | rst;
    wire ram_en  = ram_we_int | ram_re_int;
    wire opr_en  = opr_load | rst;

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
        .pc_in   (pc_in),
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

    nova8_soc_control u_ctrl (
        .clk       (gclk_core),
        .rst       (rst),
        .opcode    (opcode),
        .cond      (rs),
        .sys_op    (sys_op),
        .flags     (flags),
        .mem_wait  (mem_wait),
        .irq       (irq),
        .ie        (ie),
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
        .irq_take  (irq_take),
        .ie_set    (ie_set),
        .ie_clr    (ie_clr),
        .reti_exec (reti_exec),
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
        .w_en   (ram_we_int),
        .r_en   (ram_re_int),
        .addr   (mar),
        .w_data (rd_val),
        .r_data (ram_rdata)
    );

    always @(posedge gclk_core) begin
        if (rst) begin
            flags   <= 4'b0000;
            alu_out <= 8'h00;
            mar     <= 8'h00;
            ie      <= 1'b0;
            epc     <= 8'h00;
            eflags  <= 4'b0000;
        end else begin
            if (reti_exec)
                flags <= eflags;
            else if (flags_we)
                flags <= alu_flags;

            if (alu_load) alu_out <= alu_result;
            if (mar_load) mar     <= imm8;

            if (irq_take) begin
                epc    <= pc_out;
                eflags <= flags;
                ie     <= 1'b0;
            end else if (reti_exec) begin
                ie     <= 1'b1;
            end else if (ie_set) begin
                ie     <= 1'b1;
            end else if (ie_clr) begin
                ie     <= 1'b0;
            end
        end
    end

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

    wire [7:0] mem_rdata = is_mmio ? mmio_rdata : ram_rdata;
    assign wb_data = wb_sel ? mem_rdata : alu_out;

    assign ram_we    = ram_we_int;
    assign ram_addr  = mar;
    assign ram_wdata = rd_val;

endmodule
