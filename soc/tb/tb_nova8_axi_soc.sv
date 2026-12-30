/* verilator lint_off BLKSEQ */
/* verilator lint_off UNUSEDSIGNAL */
/* verilator lint_off SYNCASYNCNET */
/* verilator lint_off ZERODLY */
`timescale 1ns/1ps

// tb_nova8_axi_soc.sv
// End-to-end dual-clock verification testbench for nova8_axi_soc_top
// (NOVA-8-CPU + MMIO-to-AXI4-Lite bridge + AXI4-Lite-Async-FIFO)
// with live axi4lite_sva_checker bound onto the internal AXI4-Lite bus.

module tb_nova8_axi_soc;

    logic aclk    = 1'b0;
    logic pclk    = 1'b0;
    logic aresetn = 1'b0;
    logic presetn = 1'b0;

    real aclk_half = 5.0;
    real pclk_half = 13.5;

    always #(aclk_half) aclk = ~aclk;
    always #(pclk_half) pclk = ~pclk;

    logic        tx_valid;
    logic        tx_ready;
    logic [31:0] tx_data;

    logic        rx_valid;
    logic        rx_ready;
    logic [31:0] rx_data;

    logic        irq;
    logic        halted;
    logic [7:0]  pc_out;
    logic        ram_we;
    logic [7:0]  ram_addr;
    logic [7:0]  ram_wdata;

    nova8_axi_soc_top #(
        .PROG_FILE       ("soc/programs/soc_echo.hex"),
        .FIFO_ADDR_WIDTH (4)
    ) dut (
        .aclk      (aclk),
        .aresetn   (aresetn),
        .pclk      (pclk),
        .presetn   (presetn),
        .tx_valid  (tx_valid),
        .tx_ready  (tx_ready),
        .tx_data   (tx_data),
        .rx_valid  (rx_valid),
        .rx_ready  (rx_ready),
        .rx_data   (rx_data),
        .irq       (irq),
        .halted    (halted),
        .pc_out    (pc_out),
        .ram_we    (ram_we),
        .ram_addr  (ram_addr),
        .ram_wdata (ram_wdata)
    );

    // Live AXI4-Lite SVA protocol & FIFO safety checker on the internal bus
    axi4lite_sva_checker u_sva (
        .aclk           (aclk),
        .aresetn        (aresetn),
        .pclk           (pclk),
        .presetn        (presetn),
        .s_axi_awaddr   (dut.axi_awaddr),
        .s_axi_awvalid  (dut.axi_awvalid),
        .s_axi_awready  (dut.axi_awready),
        .s_axi_wdata    (dut.axi_wdata),
        .s_axi_wstrb    (dut.axi_wstrb),
        .s_axi_wvalid   (dut.axi_wvalid),
        .s_axi_wready   (dut.axi_wready),
        .s_axi_bresp    (dut.axi_bresp),
        .s_axi_bvalid   (dut.axi_bvalid),
        .s_axi_bready   (dut.axi_bready),
        .s_axi_araddr   (dut.axi_araddr),
        .s_axi_arvalid  (dut.axi_arvalid),
        .s_axi_arready  (dut.axi_arready),
        .s_axi_rdata    (dut.axi_rdata),
        .s_axi_rresp    (dut.axi_rresp),
        .s_axi_rvalid   (dut.axi_rvalid),
        .s_axi_rready   (dut.axi_rready),
        .irq            (irq),
        .tx_wfull       (dut.u_periph.tx_wfull),
        .tx_w_en        (dut.u_periph.tx_winc),
        .tx_fifo_wrst_n (dut.u_periph.fifo_aclk_rst_n),
        .tx_rempty      (dut.u_periph.tx_rempty),
        .tx_r_en        (dut.u_periph.tx_rinc),
        .tx_fifo_rrst_n (dut.u_periph.fifo_pclk_rst_n),
        .rx_wfull       (dut.u_periph.rx_wfull),
        .rx_w_en        (dut.u_periph.rx_winc),
        .rx_fifo_wrst_n (dut.u_periph.fifo_pclk_rst_n),
        .rx_rempty      (dut.u_periph.rx_rempty),
        .rx_r_en        (dut.u_periph.rx_rinc),
        .rx_fifo_rrst_n (dut.u_periph.fifo_aclk_rst_n)
    );

    // ------------------------------------------------------------------
    // pclk-domain peripheral responder: pops TX stream, applies XOR 0xA5,
    // and pushes transformed words back into RX stream with mild backpressure.
    // ------------------------------------------------------------------
    logic        resp_has_word;
    logic [31:0] resp_word;
    logic [1:0]  pclk_throttle;
    int          periph_tx_seen = 0;
    int          periph_rx_sent = 0;

    assign tx_ready = !resp_has_word && (pclk_throttle != 2'd3);
    assign rx_valid = resp_has_word;
    assign rx_data  = resp_word;

    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            resp_has_word <= 1'b0;
            resp_word     <= 32'h0;
            pclk_throttle <= 2'd0;
        end else begin
            pclk_throttle <= pclk_throttle + 2'd1;
            if (resp_has_word && rx_ready) begin
                resp_has_word  <= 1'b0;
                periph_rx_sent <= periph_rx_sent + 1;
            end else if (!resp_has_word && tx_valid && tx_ready) begin
                resp_has_word  <= 1'b1;
                resp_word      <= {24'h000000, tx_data[7:0] ^ 8'hA5};
                periph_tx_seen <= periph_tx_seen + 1;
            end
        end
    end

    // Track IRQ high/low transitions and CPU interrupt behavior in aclk domain
    int   irq_high_cycles    = 0;
    int   irq_masked_cycles  = 0;
    int   irq_take_count     = 0;
    int   reti_count         = 0;
    int   irq_err_masked     = 0;
    int   irq_err_boundary   = 0;
    int   irq_err_nested     = 0;
    int   irq_err_ret_pc     = 0;
    logic in_isr             = 1'b0;
    logic [7:0] saved_epc    = 8'h00;
    logic       check_reti_pc = 1'b0;
    int   axi_writes         = 0;
    int   axi_reads          = 0;
    int   aclk_cycles        = 0;

    always @(posedge aclk) begin
        if (!aresetn) begin
            in_isr        <= 1'b0;
            saved_epc     <= 8'h00;
            check_reti_pc <= 1'b0;
        end else begin
            aclk_cycles <= aclk_cycles + 1;
            if (irq) irq_high_cycles <= irq_high_cycles + 1;
            if (irq && !dut.u_cpu.ie) irq_masked_cycles <= irq_masked_cycles + 1;
            if (dut.axi_bvalid && dut.axi_bready) axi_writes <= axi_writes + 1;
            if (dut.axi_rvalid && dut.axi_rready) axi_reads  <= axi_reads  + 1;

            // Verify RETI restored the exact saved PC on the cycle after RETI executes
            if (check_reti_pc) begin
                if (pc_out !== saved_epc) irq_err_ret_pc <= irq_err_ret_pc + 1;
                check_reti_pc <= 1'b0;
            end

            // Verify interrupt-take invariants
            if (dut.u_cpu.irq_take) begin
                irq_take_count <= irq_take_count + 1;
                saved_epc      <= pc_out;
                if (!dut.u_cpu.ie)          irq_err_masked   <= irq_err_masked + 1;
                if (dut.u_cpu.state != 3'd0) irq_err_boundary <= irq_err_boundary + 1;
                if (in_isr)                 irq_err_nested   <= irq_err_nested + 1;
                in_isr <= 1'b1;
            end

            if (dut.u_cpu.reti_exec) begin
                reti_count    <= reti_count + 1;
                in_isr        <= 1'b0;
                check_reti_pc <= 1'b1;
            end
        end
    end

    // Self-checking helper
    int pass_cnt = 0;
    int fail_cnt = 0;

    task automatic check_byte(input string label, input logic [7:0] got, input logic [7:0] exp);
        if (got === exp) begin
            pass_cnt++;
        end else begin
            fail_cnt++;
            $display("FAIL  %s : got 0x%02x, expected 0x%02x", label, got, exp);
        end
    endtask

    task automatic check_cond(input string label, input logic cond);
        if (cond) begin
            pass_cnt++;
        end else begin
            fail_cnt++;
            $display("FAIL  %s", label);
        end
    endtask

    string ratio_name = "fast_to_slow";
    string vcd_path   = "";

    initial begin
        void'($value$plusargs("aclk_half=%f", aclk_half));
        void'($value$plusargs("pclk_half=%f", pclk_half));
        void'($value$plusargs("ratio=%s", ratio_name));
        if ($value$plusargs("vcd=%s", vcd_path)) begin
            $dumpfile(vcd_path);
            $dumpvars(0, tb_nova8_axi_soc);
        end

        // Hold both resets low for several cycles of the slower clock
        aresetn = 1'b0;
        presetn = 1'b0;
        #(aclk_half * 10 + pclk_half * 6);
        aresetn = 1'b1;
        presetn = 1'b1;

        // Wait for NOVA-8 firmware to complete and execute HLT
        begin : wait_halt
            automatic int timeout_cycles = 0;
            while (!halted && timeout_cycles < 20000) begin
                @(posedge aclk);
                timeout_cycles++;
            end
        end
        repeat (4) @(posedge aclk);

        // Verify end-to-end SoC execution
        check_cond("CPU halted cleanly", halted === 1'b1);
        check_byte("RAM[0x00] VERSION byte 0", dut.u_cpu.u_ram.mem[8'h00], 8'h00);
        check_byte("RAM[0x01] VERSION byte 2", dut.u_cpu.u_ram.mem[8'h01], 8'h01);
        check_byte("RAM[0x02] SCRATCH byte 0", dut.u_cpu.u_ram.mem[8'h02], 8'h5A);
        check_byte("RAM[0x03] SCRATCH byte 1", dut.u_cpu.u_ram.mem[8'h03], 8'hC3);

        check_byte("RAM[0x10] RX[0] (0x11^0xA5)", dut.u_cpu.u_ram.mem[8'h10], 8'hB4);
        check_byte("RAM[0x11] RX[1] (0x22^0xA5)", dut.u_cpu.u_ram.mem[8'h11], 8'h87);
        check_byte("RAM[0x12] RX[2] (0x33^0xA5)", dut.u_cpu.u_ram.mem[8'h12], 8'h96);
        check_byte("RAM[0x13] RX[3] (0x44^0xA5)", dut.u_cpu.u_ram.mem[8'h13], 8'hE1);
        check_byte("RAM[0x14] RX[4] (0x55^0xA5)", dut.u_cpu.u_ram.mem[8'h14], 8'hF0);
        check_byte("RAM[0x15] RX[5] (0x66^0xA5)", dut.u_cpu.u_ram.mem[8'h15], 8'hC3);
        check_byte("RAM[0x16] RX[6] (0x77^0xA5)", dut.u_cpu.u_ram.mem[8'h16], 8'hD2);
        check_byte("RAM[0x17] RX[7] (0x88^0xA5)", dut.u_cpu.u_ram.mem[8'h17], 8'h2D);

        check_byte("RAM[0x18] post-soft-rst RX (0x99^0xA5)", dut.u_cpu.u_ram.mem[8'h18], 8'h3C);
        check_byte("RAM[0x1F] firmware done marker", dut.u_cpu.u_ram.mem[8'h1F], 8'hAA);

        check_cond("pclk responder received all 9 TX words", periph_tx_seen == 9);
        check_cond("pclk responder returned all 9 RX words", periph_rx_sent == 9);
        check_cond("IRQ asserted during RX traffic", irq_high_cycles > 0);
        check_cond("IRQ deasserted after RX drained", irq === 1'b0);
        check_cond("IRQ taken at least once via vector 0x80", irq_take_count > 0);
        check_cond("RETI count matches IRQ take count", reti_count == irq_take_count);
        check_cond("IRQ never taken when masked (IE=0)", irq_err_masked == 0);
        check_cond("IRQ taken only at S_FETCH boundary", irq_err_boundary == 0);
        check_cond("No nested interrupt glitches", irq_err_nested == 0);
        check_cond("RETI restored exact return PC every time", irq_err_ret_pc == 0);
        check_byte("RAM[0x20] ISR drained exact 9 RX bytes", dut.u_cpu.u_ram.mem[8'h20], 8'h09);
        check_cond("RAM[0x21] ISR entry count > 0", dut.u_cpu.u_ram.mem[8'h21] > 8'h00);
        check_cond("AXI4-Lite SVA checker 0 failures", u_sva.fail_count == 0);
        check_cond("AXI4-Lite SVA BRESP exercised", u_sva.hit_bresp >= 14);
        check_cond("AXI4-Lite SVA RRESP exercised", u_sva.hit_rresp >= 20);

        $display("SOC [%s] aclk=%.1fns pclk=%.1fns | checks=%0d/%0d | axi_wr=%0d axi_rd=%0d | sva_fail=%0d (bresp=%0d rresp=%0d known=%0d) | cycles=%0d",
            ratio_name, aclk_half * 2.0, pclk_half * 2.0,
            pass_cnt, pass_cnt + fail_cnt,
            axi_writes, axi_reads,
            u_sva.fail_count, u_sva.hit_bresp, u_sva.hit_rresp, u_sva.hit_known,
            aclk_cycles);

        if (fail_cnt == 0 && u_sva.fail_count == 0)
            $display("RESULT: PASS (%s)", ratio_name);
        else
            $display("RESULT: FAIL (%s) fail=%0d sva_fail=%0d", ratio_name, fail_cnt, u_sva.fail_count);

        $finish;
    end

endmodule
