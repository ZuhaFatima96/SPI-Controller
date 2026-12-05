`timescale 1ns/1ps

module spi_system #(
  parameter data_width = 8,
  parameter cpol       = 0,
  parameter cpha       = 0,
  parameter clk_div    = 4
) (
  input  wire                  clk,
  input  wire                  rst_n,
  input  wire                  start,
  input  wire [1:0]            slave_sel,

  // master side
  input  wire [data_width-1:0] master_tx_data,
  output wire [data_width-1:0] master_rx_data,
  output wire                  busy,
  output wire                  done,

  // slave side: one tx word, rx word and rx_valid per slave
  input  wire [data_width-1:0] slave0_tx_data,
  input  wire [data_width-1:0] slave1_tx_data,
  input  wire [data_width-1:0] slave2_tx_data,
  input  wire [data_width-1:0] slave3_tx_data,
  output wire [data_width-1:0] slave0_rx_data,
  output wire [data_width-1:0] slave1_rx_data,
  output wire [data_width-1:0] slave2_rx_data,
  output wire [data_width-1:0] slave3_rx_data,
  output wire                  slave0_rx_valid,
  output wire                  slave1_rx_valid,
  output wire                  slave2_rx_valid,
  output wire                  slave3_rx_valid,

  // SPI bus, exposed so the testbench can check idle levels and chip selects
  output wire                  sclk,
  output wire                  mosi,
  output wire [3:0]            cs_n
);

  localparam num_slaves = 4;

  wire miso;                                   // value returned to the master
  wire miso0, miso1, miso2, miso3;             // each slave's own miso

 
  spi_master #(
    .data_width (data_width),
    .cpol       (cpol),
    .cpha       (cpha),
    .clk_div    (clk_div),
    .num_slaves (num_slaves)
  ) master (
    .clk       (clk),
    .rst_n     (rst_n),
    .start     (start),
    .slave_sel (slave_sel),
    .tx_data   (master_tx_data),
    .rx_data   (master_rx_data),
    .busy      (busy),
    .done      (done),
    .sclk      (sclk),
    .mosi      (mosi),
    .cs_n      (cs_n),
    .miso      (miso)
  );

 
  spi_slave #(.data_width(data_width), .cpol(cpol), .cpha(cpha)) slave0 (
    .sclk(sclk), .rst_n(rst_n), .cs_n(cs_n[0]), .mosi(mosi), .miso(miso0),
    .tx_data(slave0_tx_data), .rx_data(slave0_rx_data), .rx_valid(slave0_rx_valid)
  );

  spi_slave #(.data_width(data_width), .cpol(cpol), .cpha(cpha)) slave1 (
    .sclk(sclk), .rst_n(rst_n), .cs_n(cs_n[1]), .mosi(mosi), .miso(miso1),
    .tx_data(slave1_tx_data), .rx_data(slave1_rx_data), .rx_valid(slave1_rx_valid)
  );

  spi_slave #(.data_width(data_width), .cpol(cpol), .cpha(cpha)) slave2 (
    .sclk(sclk), .rst_n(rst_n), .cs_n(cs_n[2]), .mosi(mosi), .miso(miso2),
    .tx_data(slave2_tx_data), .rx_data(slave2_rx_data), .rx_valid(slave2_rx_valid)
  );

  spi_slave #(.data_width(data_width), .cpol(cpol), .cpha(cpha)) slave3 (
    .sclk(sclk), .rst_n(rst_n), .cs_n(cs_n[3]), .mosi(mosi), .miso(miso3),
    .tx_data(slave3_tx_data), .rx_data(slave3_rx_data), .rx_valid(slave3_rx_valid)
  );

 
  assign miso = (cs_n == 4'b1110) ? miso0 :
                (cs_n == 4'b1101) ? miso1 :
                (cs_n == 4'b1011) ? miso2 :
                (cs_n == 4'b0111) ? miso3 :
                                    1'b0;      // nobody selected

endmodule