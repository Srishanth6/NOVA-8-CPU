`timescale 1ns/1ps

// nova8_axi_soc_top.v
// Dual-clock mini-SoC top level connecting:
//   - NOVA-8-CPU (aclk domain, with maskable interrupt & MMIO stall)
//   - MMIO-to-AXI4-Lite Master Bridge (aclk domain)
//   - 1-to-2 AXI4-Lite Address Decoder + SOC_IRQ_PEND (aclk domain)
//   - Slave 0: AXI4-Lite-Async-FIFO Peripheral (aclk <-> pclk CDC)
//   - Slave 1: AXI4-Lite Countdown Timer Peripheral (aclk domain)

module nova8_axi_soc_top #(
    parameter PROG_FILE       = "soc/programs/soc_echo.hex",
    parameter FIFO_ADDR_WIDTH = 4
) (
    // CPU + AXI4-Lite bus clock domain
    input  wire        aclk,
    /* verilator lint_off SYNCASYNCNET */
    input  wire        aresetn,
    /* verilator lint_on SYNCASYNCNET */

    // External peripheral stream clock domain (asynchronous to aclk)
    input  wire        pclk,
    input  wire        presetn,

    // Peripheral-side TX stream (pclk domain: CPU -> external)
    output wire        tx_valid,
    input  wire        tx_ready,
    output wire [31:0] tx_data,

    // Peripheral-side RX stream (pclk domain: external -> CPU)
    input  wire        rx_valid,
    output wire        rx_ready,
    input  wire [31:0] rx_data,

    // Combined interrupt & CPU observability
    output wire        irq,
    output wire        halted,
    output wire [7:0]  pc_out,
    output wire        ram_we,
    output wire [7:0]  ram_addr,
    output wire [7:0]  ram_wdata
);

    wire cpu_rst = ~aresetn;

    // CPU <-> Bridge MMIO signals
    wire       mmio_req;
    wire       mmio_we;
    wire [5:0] mmio_addr;
    wire [7:0] mmio_wdata;
    wire [7:0] mmio_rdata;
    wire       mmio_ready;
    /* verilator lint_off UNUSEDSIGNAL */
    wire [1:0] mmio_resp;
    /* verilator lint_on UNUSEDSIGNAL */

    // Bridge <-> Decoder (Master bus) AXI4-Lite signals
    wire [7:0]  axi_awaddr;
    wire        axi_awvalid;
    wire        axi_awready;
    wire [31:0] axi_wdata;
    wire [3:0]  axi_wstrb;
    wire        axi_wvalid;
    wire        axi_wready;
    wire [1:0]  axi_bresp;
    wire        axi_bvalid;
    wire        axi_bready;
    wire [7:0]  axi_araddr;
    wire        axi_arvalid;
    wire        axi_arready;
    wire [31:0] axi_rdata;
    wire [1:0]  axi_rresp;
    wire        axi_rvalid;
    wire        axi_rready;

    // Decoder <-> Slave 0 (FIFO peripheral) AXI4-Lite signals
    wire [7:0]  s0_awaddr;
    wire        s0_awvalid;
    wire        s0_awready;
    wire [31:0] s0_wdata;
    wire [3:0]  s0_wstrb;
    wire        s0_wvalid;
    wire        s0_wready;
    wire [1:0]  s0_bresp;
    wire        s0_bvalid;
    wire        s0_bready;
    wire [7:0]  s0_araddr;
    wire        s0_arvalid;
    wire        s0_arready;
    wire [31:0] s0_rdata;
    wire [1:0]  s0_rresp;
    wire        s0_rvalid;
    wire        s0_rready;

    // Decoder <-> Slave 1 (Timer peripheral) AXI4-Lite signals
    wire [7:0]  s1_awaddr;
    wire        s1_awvalid;
    wire        s1_awready;
    wire [31:0] s1_wdata;
    wire [3:0]  s1_wstrb;
    wire        s1_wvalid;
    wire        s1_wready;
    wire [1:0]  s1_bresp;
    wire        s1_bvalid;
    wire        s1_bready;
    wire [7:0]  s1_araddr;
    wire        s1_arvalid;
    wire        s1_arready;
    wire [31:0] s1_rdata;
    wire [1:0]  s1_rresp;
    wire        s1_rvalid;
    wire        s1_rready;

    // Combined level-sensitive IRQ
    wire fifo_irq;
    wire timer_irq;
    assign irq = fifo_irq | timer_irq;

    nova8_soc_core #(
        .PROG_FILE (PROG_FILE)
    ) u_cpu (
        .clk        (aclk),
        .rst        (cpu_rst),
        .irq        (irq),
        .mmio_req   (mmio_req),
        .mmio_we    (mmio_we),
        .mmio_addr  (mmio_addr),
        .mmio_wdata (mmio_wdata),
        .mmio_rdata (mmio_rdata),
        .mmio_ready (mmio_ready),
        .halted     (halted),
        .pc_out     (pc_out),
        .ram_we     (ram_we),
        .ram_addr   (ram_addr),
        .ram_wdata  (ram_wdata)
    );

    nova8_axi4lite_bridge #(
        .ADDR_WIDTH (8),
        .DATA_WIDTH (32)
    ) u_bridge (
        .aclk          (aclk),
        .aresetn       (aresetn),
        .mmio_req      (mmio_req),
        .mmio_we       (mmio_we),
        .mmio_addr     (mmio_addr),
        .mmio_wdata    (mmio_wdata),
        .mmio_rdata    (mmio_rdata),
        .mmio_ready    (mmio_ready),
        .mmio_resp     (mmio_resp),
        .m_axi_awaddr  (axi_awaddr),
        .m_axi_awvalid (axi_awvalid),
        .m_axi_awready (axi_awready),
        .m_axi_wdata   (axi_wdata),
        .m_axi_wstrb   (axi_wstrb),
        .m_axi_wvalid  (axi_wvalid),
        .m_axi_wready  (axi_wready),
        .m_axi_bresp   (axi_bresp),
        .m_axi_bvalid  (axi_bvalid),
        .m_axi_bready  (axi_bready),
        .m_axi_araddr  (axi_araddr),
        .m_axi_arvalid (axi_arvalid),
        .m_axi_arready (axi_arready),
        .m_axi_rdata   (axi_rdata),
        .m_axi_rresp   (axi_rresp),
        .m_axi_rvalid  (axi_rvalid),
        .m_axi_rready  (axi_rready)
    );

    axi4lite_decoder #(
        .ADDR_WIDTH (8),
        .DATA_WIDTH (32)
    ) u_decoder (
        .aclk           (aclk),
        .aresetn        (aresetn),
        .fifo_irq       (fifo_irq),
        .timer_irq      (timer_irq),
        .s_axi_awaddr   (axi_awaddr),
        .s_axi_awvalid  (axi_awvalid),
        .s_axi_awready  (axi_awready),
        .s_axi_wdata    (axi_wdata),
        .s_axi_wstrb    (axi_wstrb),
        .s_axi_wvalid   (axi_wvalid),
        .s_axi_wready   (axi_wready),
        .s_axi_bresp    (axi_bresp),
        .s_axi_bvalid   (axi_bvalid),
        .s_axi_bready   (axi_bready),
        .s_axi_araddr   (axi_araddr),
        .s_axi_arvalid  (axi_arvalid),
        .s_axi_arready  (axi_arready),
        .s_axi_rdata    (axi_rdata),
        .s_axi_rresp    (axi_rresp),
        .s_axi_rvalid   (axi_rvalid),
        .s_axi_rready   (axi_rready),
        .m0_axi_awaddr  (s0_awaddr),
        .m0_axi_awvalid (s0_awvalid),
        .m0_axi_awready (s0_awready),
        .m0_axi_wdata   (s0_wdata),
        .m0_axi_wstrb   (s0_wstrb),
        .m0_axi_wvalid  (s0_wvalid),
        .m0_axi_wready  (s0_wready),
        .m0_axi_bresp   (s0_bresp),
        .m0_axi_bvalid  (s0_bvalid),
        .m0_axi_bready  (s0_bready),
        .m0_axi_araddr  (s0_araddr),
        .m0_axi_arvalid (s0_arvalid),
        .m0_axi_arready (s0_arready),
        .m0_axi_rdata   (s0_rdata),
        .m0_axi_rresp   (s0_rresp),
        .m0_axi_rvalid  (s0_rvalid),
        .m0_axi_rready  (s0_rready),
        .m1_axi_awaddr  (s1_awaddr),
        .m1_axi_awvalid (s1_awvalid),
        .m1_axi_awready (s1_awready),
        .m1_axi_wdata   (s1_wdata),
        .m1_axi_wstrb   (s1_wstrb),
        .m1_axi_wvalid  (s1_wvalid),
        .m1_axi_wready  (s1_wready),
        .m1_axi_bresp   (s1_bresp),
        .m1_axi_bvalid  (s1_bvalid),
        .m1_axi_bready  (s1_bready),
        .m1_axi_araddr  (s1_araddr),
        .m1_axi_arvalid (s1_arvalid),
        .m1_axi_arready (s1_arready),
        .m1_axi_rdata   (s1_rdata),
        .m1_axi_rresp   (s1_rresp),
        .m1_axi_rvalid  (s1_rvalid),
        .m1_axi_rready  (s1_rready)
    );

    axi4lite_async_fifo_top #(
        .ADDR_WIDTH      (8),
        .DATA_WIDTH      (32),
        .FIFO_ADDR_WIDTH (FIFO_ADDR_WIDTH)
    ) u_periph (
        .aclk          (aclk),
        .aresetn       (aresetn),
        .pclk          (pclk),
        .presetn       (presetn),
        .s_axi_awaddr  (s0_awaddr),
        .s_axi_awvalid (s0_awvalid),
        .s_axi_awready (s0_awready),
        .s_axi_wdata   (s0_wdata),
        .s_axi_wstrb   (s0_wstrb),
        .s_axi_wvalid  (s0_wvalid),
        .s_axi_wready  (s0_wready),
        .s_axi_bresp   (s0_bresp),
        .s_axi_bvalid  (s0_bvalid),
        .s_axi_bready  (s0_bready),
        .s_axi_araddr  (s0_araddr),
        .s_axi_arvalid (s0_arvalid),
        .s_axi_arready (s0_arready),
        .s_axi_rdata   (s0_rdata),
        .s_axi_rresp   (s0_rresp),
        .s_axi_rvalid  (s0_rvalid),
        .s_axi_rready  (s0_rready),
        .tx_valid      (tx_valid),
        .tx_ready      (tx_ready),
        .tx_data       (tx_data),
        .rx_valid      (rx_valid),
        .rx_ready      (rx_ready),
        .rx_data       (rx_data),
        .irq           (fifo_irq)
    );

    axi4lite_timer #(
        .ADDR_WIDTH (8),
        .DATA_WIDTH (32)
    ) u_timer (
        .aclk          (aclk),
        .aresetn       (aresetn),
        .s_axi_awaddr  (s1_awaddr),
        .s_axi_awvalid (s1_awvalid),
        .s_axi_awready (s1_awready),
        .s_axi_wdata   (s1_wdata),
        .s_axi_wstrb   (s1_wstrb),
        .s_axi_wvalid  (s1_wvalid),
        .s_axi_wready  (s1_wready),
        .s_axi_bresp   (s1_bresp),
        .s_axi_bvalid  (s1_bvalid),
        .s_axi_bready  (s1_bready),
        .s_axi_araddr  (s1_araddr),
        .s_axi_arvalid (s1_arvalid),
        .s_axi_arready (s1_arready),
        .s_axi_rdata   (s1_rdata),
        .s_axi_rresp   (s1_rresp),
        .s_axi_rvalid  (s1_rvalid),
        .s_axi_rready  (s1_rready),
        .timer_irq     (timer_irq)
    );

endmodule
