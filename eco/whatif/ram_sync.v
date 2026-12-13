// MEASUREMENT ONLY (not for the repo): sync-read RAM with read enable,
// output register would replace mdr in the top
module ram_sync (
    input  wire clk, input wire w_en, input wire r_en,
    input  wire [7:0] addr, input wire [7:0] w_data,
    output reg  [7:0] r_data);
    reg [7:0] mem [0:255];
    always @(posedge clk) begin
        if (w_en) mem[addr] <= w_data;
        if (r_en) r_data <= mem[addr];
    end
endmodule
