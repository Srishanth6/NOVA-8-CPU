`timescale 1ns/1ps

// tb_nova8_axi_soc_iverilog.v
// Pure Verilog-2001 end-to-end testbench for Icarus Verilog simulation of
// nova8_axi_soc_top across two asynchronous clock domains.

module tb_nova8_axi_soc_iverilog;

    reg aclk    = 1'b0;
    reg pclk    = 1'b0;
    reg aresetn = 1'b0;
    reg presetn = 1'b0;

    always #5.0  aclk = ~aclk;
    always #13.5 pclk = ~pclk;

    wire        tx_valid;
    wire        tx_ready;
    wire [31:0] tx_data;
    wire        rx_valid;
    wire        rx_ready;
    wire [31:0] rx_data;
    wire        irq;
    wire        halted;
    wire [7:0]  pc_out;
    wire        ram_we;
    wire [7:0]  ram_addr;
    wire [7:0]  ram_wdata;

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

    reg        resp_has_word;
    reg [31:0] resp_word;
    reg [1:0]  pclk_throttle;
    integer    periph_tx_seen;
    integer    periph_rx_sent;
    integer    irq_high_cycles;
    integer    pass_cnt;
    integer    fail_cnt;
    integer    timeout_cycles;

    assign tx_ready = !resp_has_word && (pclk_throttle != 2'd3);
    assign rx_valid = resp_has_word;
    assign rx_data  = resp_word;

    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            resp_has_word  <= 1'b0;
            resp_word      <= 32'h0;
            pclk_throttle  <= 2'd0;
            periph_tx_seen <= 0;
            periph_rx_sent <= 0;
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

    always @(posedge aclk) begin
        if (aresetn && irq)
            irq_high_cycles <= irq_high_cycles + 1;
    end

    task check_byte;
        input [7:0] got;
        input [7:0] exp;
        input [8*24-1:0] name;
        begin
            if (got === exp)
                pass_cnt = pass_cnt + 1;
            else begin
                fail_cnt = fail_cnt + 1;
                $display("FAIL %s: got 0x%02x exp 0x%02x", name, got, exp);
            end
        end
    endtask

    initial begin
        $dumpfile("soc/sim/soc_wave.vcd");
        $dumpvars(0, tb_nova8_axi_soc_iverilog);
        pass_cnt        = 0;
        fail_cnt        = 0;
        irq_high_cycles = 0;
        aresetn         = 1'b0;
        presetn         = 1'b0;
        #150;
        aresetn = 1'b1;
        presetn = 1'b1;

        timeout_cycles = 0;
        while (!halted && timeout_cycles < 20000) begin
            @(posedge aclk);
            timeout_cycles = timeout_cycles + 1;
        end
        repeat (4) @(posedge aclk);

        if (halted === 1'b1) pass_cnt = pass_cnt + 1;
        else begin fail_cnt = fail_cnt + 1; $display("FAIL halted"); end

        check_byte(dut.u_cpu.u_ram.mem[8'h00], 8'h00, "VERSION[0]");
        check_byte(dut.u_cpu.u_ram.mem[8'h01], 8'h01, "VERSION[2]");
        check_byte(dut.u_cpu.u_ram.mem[8'h02], 8'h5A, "SCRATCH[0]");
        check_byte(dut.u_cpu.u_ram.mem[8'h03], 8'hC3, "SCRATCH[1]");
        check_byte(dut.u_cpu.u_ram.mem[8'h10], 8'hB4, "RX[0]");
        check_byte(dut.u_cpu.u_ram.mem[8'h11], 8'h87, "RX[1]");
        check_byte(dut.u_cpu.u_ram.mem[8'h12], 8'h96, "RX[2]");
        check_byte(dut.u_cpu.u_ram.mem[8'h13], 8'hE1, "RX[3]");
        check_byte(dut.u_cpu.u_ram.mem[8'h14], 8'hF0, "RX[4]");
        check_byte(dut.u_cpu.u_ram.mem[8'h15], 8'hC3, "RX[5]");
        check_byte(dut.u_cpu.u_ram.mem[8'h16], 8'hD2, "RX[6]");
        check_byte(dut.u_cpu.u_ram.mem[8'h17], 8'h2D, "RX[7]");
        check_byte(dut.u_cpu.u_ram.mem[8'h18], 8'h3C, "RX_POST_RST");
        check_byte(dut.u_cpu.u_ram.mem[8'h1F], 8'hAA, "DONE_MARKER");
        check_byte(dut.u_cpu.u_ram.mem[8'h20], 8'h09, "RX_COUNT");
        if (dut.u_cpu.u_ram.mem[8'h22] >= 8'h03) pass_cnt = pass_cnt + 1;
        else begin fail_cnt = fail_cnt + 1; $display("FAIL timer_ticks=%0d", dut.u_cpu.u_ram.mem[8'h22]); end

        if (periph_tx_seen == 9 && periph_rx_sent == 9) pass_cnt = pass_cnt + 1;
        else begin fail_cnt = fail_cnt + 1; $display("FAIL periph counts %0d/%0d", periph_tx_seen, periph_rx_sent); end

        if (irq_high_cycles > 0 && irq === 1'b0) pass_cnt = pass_cnt + 1;
        else begin fail_cnt = fail_cnt + 1; $display("FAIL irq"); end

        $display("IVERILOG SOC: %0d/%0d checks passed (%0d failed)", pass_cnt, pass_cnt + fail_cnt, fail_cnt);
        if (fail_cnt == 0)
            $display("RESULT: ALL TESTS PASSED");
        else
            $display("RESULT: FAILED");
        $finish;
    end

endmodule
