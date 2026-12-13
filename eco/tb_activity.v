`timescale 1ns/1ps

// NOVA-8 Eco: switching-activity testbench (baseline measurement)
//
// Runs ONE program on one CPU for a fixed window of WINDOW clock cycles
// after reset, so every program is measured over the same time. After HLT
// the CPU just sits in HALT until the window ends (like a real chip that
// halts and waits for reset). Dumps a VCD for eco/toggle_count.py.
//
// Prints:
//   HLT_CYCLE   cycles from reset release to halted=1 (same count as
//               tb_cpu_programs)
//   T_START / T_HALT / T_END   times in ps, used by the toggle script to
//               split "running" and "halted" activity
//   EN_*        how many clock edges each register enable was high
//   EDGES_*     rising edges of clk and (with -DGATED) of the gated clocks
//               inside the window, for the clock-edge count
//   TRACE       pc / ram writes per cycle, to diff RTL vs gate netlist
//
// Compile RTL:   iverilog -g2012 -DPROGFILE=\"programs/fib.hex\" ...
// Compile gate:  iverilog -g2012 -DGATE ... (ROM is baked into the netlist)

module tb_activity;

    parameter WINDOW = 400;

    reg clk = 0;
    reg rst = 1;

    wire       halted, ram_we;
    wire [7:0] pc_out, ram_addr, ram_wdata;

`ifdef GATE
    nova8_top dut (
`else
    nova8_top #(.PROG_FILE(`PROGFILE)) dut (
`endif
        .clk(clk), .rst(rst), .halted(halted), .pc_out(pc_out),
        .ram_we(ram_we), .ram_addr(ram_addr), .ram_wdata(ram_wdata)
    );

    always #5 clk = ~clk;

`ifndef GATE
    // $dumpvars(0, dut) skips memories, so dump the 256 RAM words one by one
    // (the gate netlist has them as plain flip-flops, no need there)
`ifdef RAMINIT
    // preload RAM with eco/ram_init.hex (random bytes, see make_ram_init.py)
    initial $readmemh("eco/ram_init.hex", dut.u_ram.mem);
`endif
    genvar g;
    generate
        for (g = 0; g < 256; g = g + 1) begin : ramdump
            initial #0 $dumpvars(0, dut.u_ram.mem[g]);  // #0: after $dumpfile
        end
    endgenerate
`endif

    integer cyc, hlt_cycle;
    integer edges_clk = 0, edges_core = 0, edges_ram = 0;
    reg     counting = 0;

    always @(posedge clk) if (counting) edges_clk = edges_clk + 1;
`ifdef GATED
    always @(posedge dut.gclk_core) if (counting) edges_core = edges_core + 1;
    always @(posedge dut.gclk_ram)  if (counting) edges_ram  = edges_ram + 1;
`endif
    integer edges_opr = 0;
`ifdef OPRGATE
    always @(posedge dut.gclk_opr)  if (counting) edges_opr  = edges_opr + 1;
`endif
    integer en_ir, en_pc, en_rf, en_flags, en_alu, en_mdr, en_ram, st_change;
    reg [2:0] last_state;

    // count enables on each rising edge after reset
    always @(posedge clk) if (!rst) begin
        if (dut.u_ctrl.ir_load)                       en_ir    = en_ir + 1;
        if (dut.u_ctrl.pc_inc | dut.u_ctrl.pc_load)   en_pc    = en_pc + 1;
        if (dut.u_ctrl.reg_we)                        en_rf    = en_rf + 1;
        if (dut.u_ctrl.flags_we)                      en_flags = en_flags + 1;
        if (dut.u_ctrl.alu_load)                      en_alu   = en_alu + 1;
        if (dut.u_ctrl.mdr_load)                      en_mdr   = en_mdr + 1;
        if (dut.u_ctrl.mem_we)                        en_ram   = en_ram + 1;
    end

    initial begin
        $dumpfile(`VCDFILE);
        $dumpvars(0, dut);
        en_ir = 0; en_pc = 0; en_rf = 0; en_flags = 0;
        en_alu = 0; en_mdr = 0; en_ram = 0;
        hlt_cycle = -1;

        rst = 1;
        @(negedge clk);
        @(negedge clk);
        rst = 0;
        counting = 1;
        $display("T_START %0t", $time);

        for (cyc = 1; cyc <= WINDOW; cyc = cyc + 1) begin
            @(negedge clk);
            $display("TRACE %0d halted=%b pc=%h we=%b addr=%h wdata=%h",
                     cyc, halted, pc_out, ram_we, ram_addr, ram_wdata);
            if (halted === 1'b1 && hlt_cycle < 0) begin
                hlt_cycle = cyc;
                $display("T_HALT %0t", $time);
            end
        end
        counting = 0;
        $display("T_END %0t", $time);
        $display("EDGES_CLK %0d", edges_clk);
`ifdef GATED
        $display("EDGES_CORE %0d", edges_core);
        $display("EDGES_RAM %0d", edges_ram);
        $display("EDGES_OPR %0d", edges_opr);
`else
        $display("EDGES_CORE %0d", edges_clk);
        $display("EDGES_RAM %0d", edges_clk);
`endif
        $display("HLT_CYCLE %0d", hlt_cycle);
        $display("IDLE_IN_HALT %0d", (hlt_cycle < 0) ? 0 : WINDOW - hlt_cycle);
        $display("EN_IR %0d", en_ir);
        $display("EN_PC %0d", en_pc);
        $display("EN_RF %0d", en_rf);
        $display("EN_FLAGS %0d", en_flags);
        $display("EN_ALU %0d", en_alu);
        $display("EN_MDR %0d", en_mdr);
        $display("EN_RAM %0d", en_ram);
        $finish;
    end

endmodule
