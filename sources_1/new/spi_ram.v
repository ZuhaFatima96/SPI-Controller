`timescale 1ns/1ps

// Small RAM: writes on the clock edge when we = 1, read data is always available
module spi_ram #(
  parameter data_width = 8,
  parameter depth      = 4,
  parameter first_word = 8'h00   // word i starts as first_word + i
) (
  input  wire                     clk,
  input  wire                     we,
  input  wire [$clog2(depth)-1:0] addr,
  input  wire [data_width-1:0]    wdata,
  output wire [data_width-1:0]    rdata
);

  reg [data_width-1:0] mem [0:depth-1];
  integer i;

  // predefined starting values
  initial begin
    for (i = 0; i < depth; i = i + 1)
      mem[i] = first_word + i;
  end

  always @(posedge clk) begin
    if (we)
      mem[addr] <= wdata;
  end

  assign rdata = mem[addr];

endmodule
