`timescale 1ns/1ps

// nova8_axi_soc_top.v
// Dual-clock mini-SoC interconnecting NOVA-8-CPU (aclk domain) and
// AXI4-Lite-Async-FIFO (aclk <-> pclk CDC peripheral) through a lightweight
// 8-bit MMIO to 32-bit AXI4-Lite master bridge.

module nova8_axi_soc_top #(
    parameter PROG_FILE       = "soc/programs/soc_echo.hex",
    parameter FIFO_ADDR_WIDTH = 4
) (
    // CPU & AXI4-Lite clock domain
    input  wire        aclk,
    // Bridges async-reset AXI4-Lite domain to sync-reset NOVA-8 CPU
    /* verilator lint_off SYNCASYNCNET */
    input  wire        aresetn,
    /* verilator lint_on SYNCASYNCNET */

    // Peripheral streaming clock domain
    input  wire        pclk,
    input  wire        presetn,

    // Peripheral TX stream (pclk domain: NOVA-8 -> peripheral)
    output wire        tx_valid,
    input  wire        tx_ready,
    output wire [31:0] tx_data,

    // Peripheral RX stream (pclk domain: peripheral -> NOVA-8)
    input  wire        rx_valid,
    output wire        rx_ready,
    input  wire [31:0] rx_data,

    // SoC interrupt and CPU observation outputs (aclk domain)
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

    // Bridge <-> Peripheral AXI4-Lite signals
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

    axi4lite_async_fifo_top #(
        .ADDR_WIDTH      (8),
        .DATA_WIDTH      (32),
        .FIFO_ADDR_WIDTH (FIFO_ADDR_WIDTH)
    ) u_periph (
        .aclk          (aclk),
        .aresetn       (aresetn),
        .pclk          (pclk),
        .presetn       (presetn),
        .s_axi_awaddr  (axi_awaddr),
        .s_axi_awvalid (axi_awvalid),
        .s_axi_awready (axi_awready),
        .s_axi_wdata   (axi_wdata),
        .s_axi_wstrb   (axi_wstrb),
        .s_axi_wvalid  (axi_wvalid),
        .s_axi_wready  (axi_wready),
        .s_axi_bresp   (axi_bresp),
        .s_axi_bvalid  (axi_bvalid),
        .s_axi_bready  (axi_bready),
        .s_axi_araddr  (axi_araddr),
        .s_axi_arvalid (axi_arvalid),
        .s_axi_arready (axi_arready),
        .s_axi_rdata   (axi_rdata),
        .s_axi_rresp   (axi_rresp),
        .s_axi_rvalid  (axi_rvalid),
        .s_axi_rready  (axi_rready),
        .tx_valid      (tx_valid),
        .tx_ready      (tx_ready),
        .tx_data       (tx_data),
        .rx_valid      (rx_valid),
        .rx_ready      (rx_ready),
        .rx_data       (rx_data),
        .irq           (irq)
    );

endmodule
