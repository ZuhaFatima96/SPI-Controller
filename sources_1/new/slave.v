`timescale 1ns/1ps

module spi_slave #(
  parameter data_width = 8,
  parameter cpol       = 0,
  parameter cpha       = 0
) (
  input  wire                  sclk,
  input  wire                  rst_n,
  input  wire                  cs_n,
  input  wire                  mosi,
  output wire                  miso,
  input  wire [data_width-1:0] tx_data,
  output reg  [data_width-1:0] rx_data,
  output reg                   rx_valid
);

  // Same edge rule as the master
  localparam read_on_rising = (cpol == cpha);

  // posedge sample_clk = sample edge, posedge shift_clk = shift edge
  wire sample_clk = read_on_rising ? sclk : ~sclk;
  wire shift_clk  = ~sample_clk;

  reg [data_width-1:0]         tx_word;       // word latched when selected
  reg [$clog2(data_width)-1:0] tx_idx;        // 0 = bit 7 on miso
  reg                          first_edge;    // used for cpha = 1 only
  reg [data_width-1:0]         rx_shift_reg;
  reg [$clog2(data_width)-1:0] bit_count;     // samples taken so far

  initial begin
    if (data_width != 8 && data_width != 16 && data_width != 32) begin
      $display("ERROR: data_width must be 8, 16 or 32");
      $finish;
    end
    if ((cpol != 0 && cpol != 1) || (cpha != 0 && cpha != 1)) begin
      $display("ERROR: cpol and cpha must be 0 or 1");
      $finish;
    end
  end

  // 1) Latch tx_data when this slave gets selected
  always @(negedge cs_n or negedge rst_n) begin
    if (!rst_n) tx_word <= 0;
    else        tx_word <= tx_data;
  end

  // 2) TX side: move to the next bit on each shift edge
  always @(posedge shift_clk or posedge cs_n or negedge rst_n) begin
    if (!rst_n) begin
      tx_idx     <= 0;
      first_edge <= 1'b1;
    end
    else if (cs_n) begin
      tx_idx     <= 0;
      first_edge <= 1'b1;
    end
    else begin
      first_edge <= 1'b0;
      // cpha = 1: first shift edge is skipped (bit 7 must stay)
      if ((cpha == 0) || !first_edge)
        if (tx_idx < data_width - 1)
          tx_idx <= tx_idx + 1;
    end
  end

  // MISO is Z while deselected
  assign miso = cs_n ? 1'bz : tx_word[data_width-1-tx_idx];

  // 3) RX side: sample MOSI on each sample edge
  always @(posedge sample_clk or posedge cs_n or negedge rst_n) begin
    if (!rst_n) begin
      rx_shift_reg <= 0;
      bit_count    <= 0;
      rx_data      <= 0;
      rx_valid     <= 1'b0;
    end
    else if (cs_n) begin
      bit_count <= 0;
      rx_valid  <= 1'b0;          // rx_data is held
    end
    else begin
      rx_shift_reg <= {rx_shift_reg[data_width-2:0], mosi};
      bit_count    <= bit_count + 1;
      if (bit_count == data_width - 1) begin
        rx_data  <= {rx_shift_reg[data_width-2:0], mosi};
        rx_valid <= 1'b1;
      end
    end
  end

endmodule