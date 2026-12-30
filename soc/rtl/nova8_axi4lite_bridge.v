`timescale 1ns/1ps

// nova8_axi4lite_bridge.v
// Translates NOVA-8 8-bit MMIO LD/ST requests (address window 0xC0..0xFF,
// passed in as 6-bit offset mmio_addr = cpu_addr[5:0]) into spec-compliant
// 32-bit AXI4-Lite master transactions.
//
// Word address: {2'b00, mmio_addr[5:2], 2'b00}  (covers CSRs 0x00..0x3C)
// Byte lane:    mmio_addr[1:0]                  (drives WSTRB and selects RDATA byte)

module nova8_axi4lite_bridge #(
    parameter ADDR_WIDTH = 8,
    parameter DATA_WIDTH = 32
) (
    input  wire                      aclk,
    input  wire                      aresetn,

    // Simple MMIO interface from NOVA-8 SoC core
    input  wire                      mmio_req,
    input  wire                      mmio_we,
    input  wire [5:0]                mmio_addr,
    input  wire [7:0]                mmio_wdata,
    output reg  [7:0]                mmio_rdata,
    output wire                      mmio_ready,
    output reg  [1:0]                mmio_resp,

    // AXI4-Lite Master Interface
    output reg  [ADDR_WIDTH-1:0]     m_axi_awaddr,
    output reg                       m_axi_awvalid,
    input  wire                      m_axi_awready,

    output reg  [DATA_WIDTH-1:0]     m_axi_wdata,
    output reg  [(DATA_WIDTH/8)-1:0] m_axi_wstrb,
    output reg                       m_axi_wvalid,
    input  wire                      m_axi_wready,

    input  wire [1:0]                m_axi_bresp,
    input  wire                      m_axi_bvalid,
    output reg                       m_axi_bready,

    output reg  [ADDR_WIDTH-1:0]     m_axi_araddr,
    output reg                       m_axi_arvalid,
    input  wire                      m_axi_arready,

    input  wire [DATA_WIDTH-1:0]     m_axi_rdata,
    input  wire [1:0]                m_axi_rresp,
    input  wire                      m_axi_rvalid,
    output reg                       m_axi_rready
);

    localparam [2:0] ST_IDLE      = 3'd0;
    localparam [2:0] ST_W_ISSUE   = 3'd1;
    localparam [2:0] ST_W_RESP    = 3'd2;
    localparam [2:0] ST_R_ISSUE   = 3'd3;
    localparam [2:0] ST_R_RESP    = 3'd4;

    reg [2:0] state;
    reg [1:0] lane_q;

    wire w_done_now = (state == ST_W_RESP) && m_axi_bvalid && m_axi_bready;
    wire r_done_now = (state == ST_R_RESP) && m_axi_rvalid && m_axi_rready;

    // Release the CPU wait state on the exact clock edge the AXI response completes.
    assign mmio_ready = w_done_now || r_done_now;

    // Select the requested byte lane from 32-bit RDATA
    reg [7:0] rdata_byte;
    always @(*) begin
        case (lane_q)
            2'd0:    rdata_byte = m_axi_rdata[7:0];
            2'd1:    rdata_byte = m_axi_rdata[15:8];
            2'd2:    rdata_byte = m_axi_rdata[23:16];
            default: rdata_byte = m_axi_rdata[31:24];
        endcase
    end

    // Position the 8-bit write byte into its lane.
    // TX_DATA (AXI offset 0x14) is a word-wide FIFO port and the peripheral
    // rejects any write with WSTRB != 4'b1111, so a TX_DATA store always
    // sends the CPU byte zero-extended in the low byte with all strobes set.
    wire tx_data_wr = (mmio_addr[5:2] == 4'h5);

    reg [31:0] wdata_aligned;
    reg [3:0]  wstrb_aligned;
    always @(*) begin
        if (tx_data_wr) begin
            wdata_aligned = {24'h000000, mmio_wdata};
            wstrb_aligned = 4'b1111;
        end else case (mmio_addr[1:0])
            2'd0: begin
                wdata_aligned = {24'h000000, mmio_wdata};
                wstrb_aligned = 4'b0001;
            end
            2'd1: begin
                wdata_aligned = {16'h0000, mmio_wdata, 8'h00};
                wstrb_aligned = 4'b0010;
            end
            2'd2: begin
                wdata_aligned = {8'h00, mmio_wdata, 16'h0000};
                wstrb_aligned = 4'b0100;
            end
            default: begin
                wdata_aligned = {mmio_wdata, 24'h000000};
                wstrb_aligned = 4'b1000;
            end
        endcase
    end

    wire aw_handshake = m_axi_awvalid && m_axi_awready;
    wire w_handshake  = m_axi_wvalid  && m_axi_wready;

    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            state         <= ST_IDLE;
            lane_q        <= 2'd0;
            mmio_rdata    <= 8'h00;
            mmio_resp     <= 2'b00;
            m_axi_awaddr  <= {ADDR_WIDTH{1'b0}};
            m_axi_awvalid <= 1'b0;
            m_axi_wdata   <= {DATA_WIDTH{1'b0}};
            m_axi_wstrb   <= {(DATA_WIDTH/8){1'b0}};
            m_axi_wvalid  <= 1'b0;
            m_axi_bready  <= 1'b0;
            m_axi_araddr  <= {ADDR_WIDTH{1'b0}};
            m_axi_arvalid <= 1'b0;
            m_axi_rready  <= 1'b0;
        end else begin
            case (state)
                ST_IDLE: begin
                    if (mmio_req) begin
                        lane_q <= mmio_addr[1:0];
                        if (mmio_we) begin
                            m_axi_awaddr  <= {2'b00, mmio_addr[5:2], 2'b00};
                            m_axi_awvalid <= 1'b1;
                            m_axi_wdata   <= wdata_aligned;
                            m_axi_wstrb   <= wstrb_aligned;
                            m_axi_wvalid  <= 1'b1;
                            m_axi_bready  <= 1'b0;
                            state         <= ST_W_ISSUE;
                        end else begin
                            m_axi_araddr  <= {2'b00, mmio_addr[5:2], 2'b00};
                            m_axi_arvalid <= 1'b1;
                            m_axi_rready  <= 1'b0;
                            state         <= ST_R_ISSUE;
                        end
                    end
                end

                ST_W_ISSUE: begin
                    if (aw_handshake)
                        m_axi_awvalid <= 1'b0;
                    if (w_handshake)
                        m_axi_wvalid <= 1'b0;

                    if ((!m_axi_awvalid || aw_handshake) &&
                        (!m_axi_wvalid  || w_handshake)) begin
                        m_axi_bready <= 1'b1;
                        state        <= ST_W_RESP;
                    end
                end

                ST_W_RESP: begin
                    if (m_axi_bvalid && m_axi_bready) begin
                        m_axi_bready <= 1'b0;
                        mmio_resp    <= m_axi_bresp;
                        state        <= ST_IDLE;
                    end
                end

                ST_R_ISSUE: begin
                    if (m_axi_arvalid && m_axi_arready) begin
                        m_axi_arvalid <= 1'b0;
                        m_axi_rready  <= 1'b1;
                        state         <= ST_R_RESP;
                    end
                end

                ST_R_RESP: begin
                    if (m_axi_rvalid && m_axi_rready) begin
                        m_axi_rready <= 1'b0;
                        mmio_rdata   <= rdata_byte;
                        mmio_resp    <= m_axi_rresp;
                        state        <= ST_IDLE;
                    end
                end

                default: begin
                    state <= ST_IDLE;
                end
            endcase
        end
    end

endmodule
