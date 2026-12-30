`timescale 1ns/1ps

// axi4lite_timer.v
// 32-bit AXI4-Lite countdown timer peripheral (aclk domain, Verilog-2001).
//
// Register map (byte offsets):
//   0x00  CTRL    [0]=ENABLE, [1]=AUTO_RELOAD, [2]=IRQ_EN, [15:8]=PRESCALER
//   0x04  LOAD    32-bit reload value (byte-writable via WSTRB)
//   0x08  COUNT   32-bit current counter value (read-only; writes -> SLVERR)
//   0x0C  STATUS  [0]=EXPIRED (sticky, W1C: write 1 to bit 0 to clear)

module axi4lite_timer #(
    parameter ADDR_WIDTH = 8,
    parameter DATA_WIDTH = 32
) (
    input  wire                      aclk,
    input  wire                      aresetn,

    input  wire [ADDR_WIDTH-1:0]     s_axi_awaddr,
    input  wire                      s_axi_awvalid,
    output wire                      s_axi_awready,

    input  wire [DATA_WIDTH-1:0]     s_axi_wdata,
    input  wire [(DATA_WIDTH/8)-1:0] s_axi_wstrb,
    input  wire                      s_axi_wvalid,
    output wire                      s_axi_wready,

    output wire [1:0]                s_axi_bresp,
    output wire                      s_axi_bvalid,
    input  wire                      s_axi_bready,

    input  wire [ADDR_WIDTH-1:0]     s_axi_araddr,
    input  wire                      s_axi_arvalid,
    output wire                      s_axi_arready,

    output wire [DATA_WIDTH-1:0]     s_axi_rdata,
    output wire [1:0]                s_axi_rresp,
    output wire                      s_axi_rvalid,
    input  wire                      s_axi_rready,

    output wire                      timer_irq
);

    localparam [ADDR_WIDTH-1:0] ADDR_CTRL   = 8'h00;
    localparam [ADDR_WIDTH-1:0] ADDR_LOAD   = 8'h04;
    localparam [ADDR_WIDTH-1:0] ADDR_COUNT  = 8'h08;
    localparam [ADDR_WIDTH-1:0] ADDR_STATUS = 8'h0C;

    wire                      reg_wr_en;
    wire [ADDR_WIDTH-1:0]     reg_wr_addr;
    wire [DATA_WIDTH-1:0]     reg_wr_data;
    wire [(DATA_WIDTH/8)-1:0] reg_wr_strb;
    reg                       reg_wr_err;

    wire                      reg_rd_en;
    wire [ADDR_WIDTH-1:0]     reg_rd_addr;
    reg  [DATA_WIDTH-1:0]     reg_rd_data;
    reg                       reg_rd_err;

    axi4lite_slave #(
        .ADDR_WIDTH (ADDR_WIDTH),
        .DATA_WIDTH (DATA_WIDTH)
    ) u_axi_slave (
        .aclk          (aclk),
        .aresetn       (aresetn),
        .s_axi_awaddr  (s_axi_awaddr),
        .s_axi_awvalid (s_axi_awvalid),
        .s_axi_awready (s_axi_awready),
        .s_axi_wdata   (s_axi_wdata),
        .s_axi_wstrb   (s_axi_wstrb),
        .s_axi_wvalid  (s_axi_wvalid),
        .s_axi_wready  (s_axi_wready),
        .s_axi_bresp   (s_axi_bresp),
        .s_axi_bvalid  (s_axi_bvalid),
        .s_axi_bready  (s_axi_bready),
        .s_axi_araddr  (s_axi_araddr),
        .s_axi_arvalid (s_axi_arvalid),
        .s_axi_arready (s_axi_arready),
        .s_axi_rdata   (s_axi_rdata),
        .s_axi_rresp   (s_axi_rresp),
        .s_axi_rvalid  (s_axi_rvalid),
        .s_axi_rready  (s_axi_rready),
        .reg_wr_en     (reg_wr_en),
        .reg_wr_addr   (reg_wr_addr),
        .reg_wr_data   (reg_wr_data),
        .reg_wr_strb   (reg_wr_strb),
        .reg_wr_err    (reg_wr_err),
        .reg_rd_en     (reg_rd_en),
        .reg_rd_addr   (reg_rd_addr),
        .reg_rd_data   (reg_rd_data),
        .reg_rd_err    (reg_rd_err)
    );

    reg        ctrl_enable;
    reg        ctrl_auto_reload;
    reg        ctrl_irq_en;
    reg [7:0]  ctrl_prescaler;
    reg [31:0] load_reg;
    reg [31:0] count_reg;
    reg [7:0]  presc_cnt;
    reg        status_expired;

    assign timer_irq = status_expired && ctrl_irq_en;

    always @(*) begin
        reg_wr_err = 1'b0;
        case (reg_wr_addr)
            ADDR_CTRL,
            ADDR_LOAD,
            ADDR_STATUS: reg_wr_err = 1'b0;
            default:     reg_wr_err = 1'b1;
        endcase
    end

    always @(*) begin
        reg_rd_data = 32'h0000_0000;
        reg_rd_err  = 1'b0;
        case (reg_rd_addr)
            ADDR_CTRL:   reg_rd_data = {16'h0000, ctrl_prescaler, 5'b00000, ctrl_irq_en, ctrl_auto_reload, ctrl_enable};
            ADDR_LOAD:   reg_rd_data = load_reg;
            ADDR_COUNT:  reg_rd_data = count_reg;
            ADDR_STATUS: reg_rd_data = {31'd0, status_expired};
            default:     reg_rd_err  = 1'b1;
        endcase
    end

    /* verilator lint_off UNUSEDSIGNAL */
    wire _unused_rd_en = reg_rd_en;
    /* verilator lint_on UNUSEDSIGNAL */

    wire presc_tick = (presc_cnt == ctrl_prescaler);

    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            ctrl_enable      <= 1'b0;
            ctrl_auto_reload <= 1'b0;
            ctrl_irq_en      <= 1'b0;
            ctrl_prescaler   <= 8'h00;
            load_reg         <= 32'h0000_0000;
            count_reg        <= 32'h0000_0000;
            presc_cnt        <= 8'h00;
            status_expired   <= 1'b0;
        end else begin
            // Countdown logic when enabled
            if (ctrl_enable) begin
                if (presc_tick) begin
                    presc_cnt <= 8'h00;
                    if (count_reg <= 32'd1) begin
                        status_expired <= 1'b1;
                        if (ctrl_auto_reload) begin
                            count_reg <= load_reg;
                        end else begin
                            count_reg   <= 32'h0000_0000;
                            ctrl_enable <= 1'b0;
                        end
                    end else begin
                        count_reg <= count_reg - 32'd1;
                    end
                end else begin
                    presc_cnt <= presc_cnt + 8'd1;
                end
            end else begin
                presc_cnt <= 8'h00;
            end

            // Register writes (override countdown updates on the same cycle)
            if (reg_wr_en && !reg_wr_err) begin
                case (reg_wr_addr)
                    ADDR_CTRL: begin
                        if (reg_wr_strb[0]) begin
                            ctrl_enable      <= reg_wr_data[0];
                            ctrl_auto_reload <= reg_wr_data[1];
                            ctrl_irq_en      <= reg_wr_data[2];
                            if (reg_wr_data[0] && !ctrl_enable) begin
                                count_reg <= load_reg;
                                presc_cnt <= 8'h00;
                            end
                        end
                        if (reg_wr_strb[1]) begin
                            ctrl_prescaler <= reg_wr_data[15:8];
                        end
                    end

                    ADDR_LOAD: begin
                        if (reg_wr_strb[0]) load_reg[7:0]   <= reg_wr_data[7:0];
                        if (reg_wr_strb[1]) load_reg[15:8]  <= reg_wr_data[15:8];
                        if (reg_wr_strb[2]) load_reg[23:16] <= reg_wr_data[23:16];
                        if (reg_wr_strb[3]) load_reg[31:24] <= reg_wr_data[31:24];
                        if (!ctrl_enable) begin
                            if (reg_wr_strb[0]) count_reg[7:0]   <= reg_wr_data[7:0];
                            if (reg_wr_strb[1]) count_reg[15:8]  <= reg_wr_data[15:8];
                            if (reg_wr_strb[2]) count_reg[23:16] <= reg_wr_data[23:16];
                            if (reg_wr_strb[3]) count_reg[31:24] <= reg_wr_data[31:24];
                        end
                    end

                    ADDR_STATUS: begin
                        if (reg_wr_strb[0] && reg_wr_data[0])
                            status_expired <= 1'b0;
                    end

                    default: ;
                endcase
            end
        end
    end

endmodule
