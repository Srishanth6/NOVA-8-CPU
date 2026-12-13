// MEASUREMENT ONLY (not for the repo): v1 data_ram with a DEPTH parameter
module ram_param #(parameter AW = 8) (
    input  wire clk, input wire w_en,
    input  wire [AW-1:0] addr, input wire [7:0] w_data,
    output wire [7:0] r_data);
    reg [7:0] mem [0:(1<<AW)-1];
    always @(posedge clk) if (w_en) mem[addr] <= w_data;
    assign r_data = mem[addr];
endmodule
