`timescale 1ns/1ps

// axi4lite_decoder.v
// 1-to-2 AXI4-Lite address decoder/interconnect (aclk domain, Verilog-2001)
// with a built-in read-only SOC_IRQ_PEND status register and DECERR on unmapped
// addresses.
//
// Address map (8-bit AXI byte offset; CPU MMIO = 0xC0 + offset):
//   0x00..0x23 (CPU 0xC0..0xE3) -> Slave 0: AXI4-Lite Async-FIFO peripheral
//   0x24..0x2B (CPU 0xE4..0xEB) -> Unmapped (returns DECERR = 2'b11)
//   0x2C       (CPU 0xEC)       -> SOC_IRQ_PEND (RO: [0]=fifo_irq, [1]=timer_irq; WR->SLVERR)
//   0x30..0x3F (CPU 0xF0..0xFF) -> Slave 1: AXI4-Lite Timer (local offset = addr[3:0])
//   0x40..0xFF                  -> Unmapped (returns DECERR = 2'b11)

module axi4lite_decoder #(
    parameter ADDR_WIDTH = 8,
    parameter DATA_WIDTH = 32
) (
    input  wire                      aclk,
    input  wire                      aresetn,

    // IRQ inputs for SOC_IRQ_PEND (0x2C)
    input  wire                      fifo_irq,
    input  wire                      timer_irq,

    // Upstream Slave Port (from Master / Bridge)
    input  wire [ADDR_WIDTH-1:0]     s_axi_awaddr,
    input  wire                      s_axi_awvalid,
    output wire                      s_axi_awready,

    input  wire [DATA_WIDTH-1:0]     s_axi_wdata,
    input  wire [(DATA_WIDTH/8)-1:0] s_axi_wstrb,
    input  wire                      s_axi_wvalid,
    output wire                      s_axi_wready,

    output reg  [1:0]                s_axi_bresp,
    output reg                       s_axi_bvalid,
    input  wire                      s_axi_bready,

    input  wire [ADDR_WIDTH-1:0]     s_axi_araddr,
    input  wire                      s_axi_arvalid,
    output wire                      s_axi_arready,

    output reg  [DATA_WIDTH-1:0]     s_axi_rdata,
    output reg  [1:0]                s_axi_rresp,
    output reg                       s_axi_rvalid,
    input  wire                      s_axi_rready,

    // Downstream Master Port 0 (FIFO peripheral, 0x00..0x23)
    output reg  [ADDR_WIDTH-1:0]     m0_axi_awaddr,
    output reg                       m0_axi_awvalid,
    input  wire                      m0_axi_awready,

    output reg  [DATA_WIDTH-1:0]     m0_axi_wdata,
    output reg  [(DATA_WIDTH/8)-1:0] m0_axi_wstrb,
    output reg                       m0_axi_wvalid,
    input  wire                      m0_axi_wready,

    input  wire [1:0]                m0_axi_bresp,
    input  wire                      m0_axi_bvalid,
    output reg                       m0_axi_bready,

    output reg  [ADDR_WIDTH-1:0]     m0_axi_araddr,
    output reg                       m0_axi_arvalid,
    input  wire                      m0_axi_arready,

    input  wire [DATA_WIDTH-1:0]     m0_axi_rdata,
    input  wire [1:0]                m0_axi_rresp,
    input  wire                      m0_axi_rvalid,
    output reg                       m0_axi_rready,

    // Downstream Master Port 1 (Timer peripheral, 0x30..0x3F -> local 0x00..0x0F)
    output reg  [ADDR_WIDTH-1:0]     m1_axi_awaddr,
    output reg                       m1_axi_awvalid,
    input  wire                      m1_axi_awready,

    output reg  [DATA_WIDTH-1:0]     m1_axi_wdata,
    output reg  [(DATA_WIDTH/8)-1:0] m1_axi_wstrb,
    output reg                       m1_axi_wvalid,
    input  wire                      m1_axi_wready,

    input  wire [1:0]                m1_axi_bresp,
    input  wire                      m1_axi_bvalid,
    output reg                       m1_axi_bready,

    output reg  [ADDR_WIDTH-1:0]     m1_axi_araddr,
    output reg                       m1_axi_arvalid,
    input  wire                      m1_axi_arready,

    input  wire [DATA_WIDTH-1:0]     m1_axi_rdata,
    input  wire [1:0]                m1_axi_rresp,
    input  wire                      m1_axi_rvalid,
    output reg                       m1_axi_rready
);

    localparam [1:0] RESP_OKAY   = 2'b00;
    localparam [1:0] RESP_SLVERR = 2'b10;
    localparam [1:0] RESP_DECERR = 2'b11;

    localparam [1:0] TGT_S0       = 2'd0;
    localparam [1:0] TGT_S1       = 2'd1;
    localparam [1:0] TGT_IRQ_PEND = 2'd2;
    localparam [1:0] TGT_DECERR   = 2'd3;

    function [1:0] decode_addr;
        input [ADDR_WIDTH-1:0] addr;
        begin
            if (addr <= 8'h23)
                decode_addr = TGT_S0;
            else if (addr[7:2] == 6'h0B) // 0x2C..0x2F
                decode_addr = TGT_IRQ_PEND;
            else if (addr >= 8'h30 && addr <= 8'h3F)
                decode_addr = TGT_S1;
            else
                decode_addr = TGT_DECERR;
        end
    endfunction

    // -------------------------------------------------------------------------
    // Write channel FSM
    // -------------------------------------------------------------------------
    localparam [1:0] WR_IDLE   = 2'd0;
    localparam [1:0] WR_FWD    = 2'd1;
    localparam [1:0] WR_WAIT_B = 2'd2;
    localparam [1:0] WR_RESP   = 2'd3;

    reg [1:0] wr_state;
    reg [1:0] wr_tgt;

    wire wr_accept = (wr_state == WR_IDLE) && s_axi_awvalid && s_axi_wvalid;
    assign s_axi_awready = wr_accept;
    assign s_axi_wready  = wr_accept;

    wire [1:0] wr_dec = decode_addr(s_axi_awaddr);

    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            wr_state       <= WR_IDLE;
            wr_tgt         <= TGT_DECERR;
            s_axi_bvalid   <= 1'b0;
            s_axi_bresp    <= RESP_OKAY;
            m0_axi_awaddr  <= {ADDR_WIDTH{1'b0}};
            m0_axi_awvalid <= 1'b0;
            m0_axi_wdata   <= {DATA_WIDTH{1'b0}};
            m0_axi_wstrb   <= {(DATA_WIDTH/8){1'b0}};
            m0_axi_wvalid  <= 1'b0;
            m0_axi_bready  <= 1'b0;
            m1_axi_awaddr  <= {ADDR_WIDTH{1'b0}};
            m1_axi_awvalid <= 1'b0;
            m1_axi_wdata   <= {DATA_WIDTH{1'b0}};
            m1_axi_wstrb   <= {(DATA_WIDTH/8){1'b0}};
            m1_axi_wvalid  <= 1'b0;
            m1_axi_bready  <= 1'b0;
        end else begin
            case (wr_state)
                WR_IDLE: begin
                    if (wr_accept) begin
                        wr_tgt <= wr_dec;
                        if (wr_dec == TGT_S0) begin
                            m0_axi_awaddr  <= s_axi_awaddr;
                            m0_axi_awvalid <= 1'b1;
                            m0_axi_wdata   <= s_axi_wdata;
                            m0_axi_wstrb   <= s_axi_wstrb;
                            m0_axi_wvalid  <= 1'b1;
                            wr_state       <= WR_FWD;
                        end else if (wr_dec == TGT_S1) begin
                            m1_axi_awaddr  <= {4'h0, s_axi_awaddr[3:0]};
                            m1_axi_awvalid <= 1'b1;
                            m1_axi_wdata   <= s_axi_wdata;
                            m1_axi_wstrb   <= s_axi_wstrb;
                            m1_axi_wvalid  <= 1'b1;
                            wr_state       <= WR_FWD;
                        end else if (wr_dec == TGT_IRQ_PEND) begin
                            s_axi_bvalid <= 1'b1;
                            s_axi_bresp  <= RESP_SLVERR;
                            wr_state     <= WR_RESP;
                        end else begin
                            s_axi_bvalid <= 1'b1;
                            s_axi_bresp  <= RESP_DECERR;
                            wr_state     <= WR_RESP;
                        end
                    end
                end

                WR_FWD: begin
                    if (wr_tgt == TGT_S0) begin
                        if (m0_axi_awvalid && m0_axi_awready) m0_axi_awvalid <= 1'b0;
                        if (m0_axi_wvalid  && m0_axi_wready)  m0_axi_wvalid  <= 1'b0;
                        if ((!m0_axi_awvalid || m0_axi_awready) &&
                            (!m0_axi_wvalid  || m0_axi_wready)) begin
                            m0_axi_bready <= 1'b1;
                            wr_state      <= WR_WAIT_B;
                        end
                    end else begin
                        if (m1_axi_awvalid && m1_axi_awready) m1_axi_awvalid <= 1'b0;
                        if (m1_axi_wvalid  && m1_axi_wready)  m1_axi_wvalid  <= 1'b0;
                        if ((!m1_axi_awvalid || m1_axi_awready) &&
                            (!m1_axi_wvalid  || m1_axi_wready)) begin
                            m1_axi_bready <= 1'b1;
                            wr_state      <= WR_WAIT_B;
                        end
                    end
                end

                WR_WAIT_B: begin
                    if (wr_tgt == TGT_S0) begin
                        if (m0_axi_bvalid && m0_axi_bready) begin
                            m0_axi_bready <= 1'b0;
                            s_axi_bvalid  <= 1'b1;
                            s_axi_bresp   <= m0_axi_bresp;
                            wr_state      <= WR_RESP;
                        end
                    end else begin
                        if (m1_axi_bvalid && m1_axi_bready) begin
                            m1_axi_bready <= 1'b0;
                            s_axi_bvalid  <= 1'b1;
                            s_axi_bresp   <= m1_axi_bresp;
                            wr_state      <= WR_RESP;
                        end
                    end
                end

                WR_RESP: begin
                    if (s_axi_bvalid && s_axi_bready) begin
                        s_axi_bvalid <= 1'b0;
                        wr_state     <= WR_IDLE;
                    end
                end

                default: wr_state <= WR_IDLE;
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // Read channel FSM
    // -------------------------------------------------------------------------
    localparam [1:0] RD_IDLE   = 2'd0;
    localparam [1:0] RD_FWD    = 2'd1;
    localparam [1:0] RD_WAIT_R = 2'd2;
    localparam [1:0] RD_RESP   = 2'd3;

    reg [1:0] rd_state;
    reg [1:0] rd_tgt;

    wire rd_accept = (rd_state == RD_IDLE) && s_axi_arvalid;
    assign s_axi_arready = rd_accept;

    wire [1:0] rd_dec = decode_addr(s_axi_araddr);

    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            rd_state       <= RD_IDLE;
            rd_tgt         <= TGT_DECERR;
            s_axi_rvalid   <= 1'b0;
            s_axi_rdata    <= {DATA_WIDTH{1'b0}};
            s_axi_rresp    <= RESP_OKAY;
            m0_axi_araddr  <= {ADDR_WIDTH{1'b0}};
            m0_axi_arvalid <= 1'b0;
            m0_axi_rready  <= 1'b0;
            m1_axi_araddr  <= {ADDR_WIDTH{1'b0}};
            m1_axi_arvalid <= 1'b0;
            m1_axi_rready  <= 1'b0;
        end else begin
            case (rd_state)
                RD_IDLE: begin
                    if (rd_accept) begin
                        rd_tgt <= rd_dec;
                        if (rd_dec == TGT_S0) begin
                            m0_axi_araddr  <= s_axi_araddr;
                            m0_axi_arvalid <= 1'b1;
                            rd_state       <= RD_FWD;
                        end else if (rd_dec == TGT_S1) begin
                            m1_axi_araddr  <= {4'h0, s_axi_araddr[3:0]};
                            m1_axi_arvalid <= 1'b1;
                            rd_state       <= RD_FWD;
                        end else if (rd_dec == TGT_IRQ_PEND) begin
                            s_axi_rvalid <= 1'b1;
                            s_axi_rdata  <= {30'd0, timer_irq, fifo_irq};
                            s_axi_rresp  <= RESP_OKAY;
                            rd_state     <= RD_RESP;
                        end else begin
                            s_axi_rvalid <= 1'b1;
                            s_axi_rdata  <= {DATA_WIDTH{1'b0}};
                            s_axi_rresp  <= RESP_DECERR;
                            rd_state     <= RD_RESP;
                        end
                    end
                end

                RD_FWD: begin
                    if (rd_tgt == TGT_S0) begin
                        if (m0_axi_arvalid && m0_axi_arready) begin
                            m0_axi_arvalid <= 1'b0;
                            m0_axi_rready  <= 1'b1;
                            rd_state       <= RD_WAIT_R;
                        end
                    end else begin
                        if (m1_axi_arvalid && m1_axi_arready) begin
                            m1_axi_arvalid <= 1'b0;
                            m1_axi_rready  <= 1'b1;
                            rd_state       <= RD_WAIT_R;
                        end
                    end
                end

                RD_WAIT_R: begin
                    if (rd_tgt == TGT_S0) begin
                        if (m0_axi_rvalid && m0_axi_rready) begin
                            m0_axi_rready <= 1'b0;
                            s_axi_rvalid  <= 1'b1;
                            s_axi_rdata   <= m0_axi_rdata;
                            s_axi_rresp   <= m0_axi_rresp;
                            rd_state      <= RD_RESP;
                        end
                    end else begin
                        if (m1_axi_rvalid && m1_axi_rready) begin
                            m1_axi_rready <= 1'b0;
                            s_axi_rvalid  <= 1'b1;
                            s_axi_rdata   <= m1_axi_rdata;
                            s_axi_rresp   <= m1_axi_rresp;
                            rd_state      <= RD_RESP;
                        end
                    end
                end

                RD_RESP: begin
                    if (s_axi_rvalid && s_axi_rready) begin
                        s_axi_rvalid <= 1'b0;
                        rd_state     <= RD_IDLE;
                    end
                end

                default: rd_state <= RD_IDLE;
            endcase
        end
    end

endmodule
