`timescale 1ns/1ps

// RAM test: one master and four slaves, each with its own RAM.
// The master swaps every RAM word with slave0, then slave1, slave2, slave3
// (Slave 1-4 in the manual). Each swap is one full-duplex SPI transfer.
module spi_ram_system #(
  parameter data_width = 8,
  parameter cpol       = 0,
  parameter cpha       = 0,
  parameter clk_div    = 4,
  parameter depth      = 4
) (
  input  wire clk,
  input  wire rst_n,
  output reg  finished
);

  // controller states
  localparam s_start  = 3'd0;
  localparam s_wait   = 3'd1;
  localparam s_write  = 3'd2;
  localparam s_next   = 3'd3;
  localparam s_finish = 3'd4;

  reg [2:0]               state;
  reg [1:0]               slave_idx;   // slave we are swapping with
  reg [$clog2(depth)-1:0] addr;        // RAM word being swapped
  reg                     start;

  wire                  busy, done;
  wire                  sclk, mosi;
  wire [3:0]            cs_n;
  wire [data_width-1:0] m_ram_out, s0_ram_out, s1_ram_out, s2_ram_out, s3_ram_out;
  wire [data_width-1:0] m_rx, s0_rx, s1_rx, s2_rx, s3_rx;
  wire                  s0_valid, s1_valid, s2_valid, s3_valid;

  // RAMs store the received words in the idle cycle after each transfer
  wire write_now = (state == s_write);

  // ------------------------------------------------------------
  // Five RAMs, each starting with different data
  // ------------------------------------------------------------
  spi_ram #(.data_width(data_width), .depth(depth), .first_word(8'hA0)) master_ram (
    .clk(clk), .we(write_now), .addr(addr), .wdata(m_rx), .rdata(m_ram_out));

  spi_ram #(.data_width(data_width), .depth(depth), .first_word(8'hB0)) slave0_ram (
    .clk(clk), .we(write_now && slave_idx == 0), .addr(addr), .wdata(s0_rx), .rdata(s0_ram_out));

  spi_ram #(.data_width(data_width), .depth(depth), .first_word(8'hC0)) slave1_ram (
    .clk(clk), .we(write_now && slave_idx == 1), .addr(addr), .wdata(s1_rx), .rdata(s1_ram_out));

  spi_ram #(.data_width(data_width), .depth(depth), .first_word(8'hD0)) slave2_ram (
    .clk(clk), .we(write_now && slave_idx == 2), .addr(addr), .wdata(s2_rx), .rdata(s2_ram_out));

  spi_ram #(.data_width(data_width), .depth(depth), .first_word(8'hE0)) slave3_ram (
    .clk(clk), .we(write_now && slave_idx == 3), .addr(addr), .wdata(s3_rx), .rdata(s3_ram_out));

  // ------------------------------------------------------------
  // The SPI system from part C: each device sends its RAM word
  // ------------------------------------------------------------
  spi_system #(
    .data_width(data_width), .cpol(cpol), .cpha(cpha), .clk_div(clk_div)
  ) spi (
    .clk(clk), .rst_n(rst_n), .start(start), .slave_sel(slave_idx),
    .master_tx_data(m_ram_out), .master_rx_data(m_rx),
    .busy(busy), .done(done),
    .slave0_tx_data(s0_ram_out), .slave1_tx_data(s1_ram_out),
    .slave2_tx_data(s2_ram_out), .slave3_tx_data(s3_ram_out),
    .slave0_rx_data(s0_rx), .slave1_rx_data(s1_rx),
    .slave2_rx_data(s2_rx), .slave3_rx_data(s3_rx),
    .slave0_rx_valid(s0_valid), .slave1_rx_valid(s1_valid),
    .slave2_rx_valid(s2_valid), .slave3_rx_valid(s3_valid),
    .sclk(sclk), .mosi(mosi), .cs_n(cs_n)
  );

  // ------------------------------------------------------------
  // Controller: start -> wait for done -> write RAMs -> next word
  // ------------------------------------------------------------
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state     <= s_start;
      slave_idx <= 0;
      addr      <= 0;
      start     <= 0;
      finished  <= 0;
    end
    else begin
      start <= 0;

      case (state)

        s_start: begin              // RAM words are already on tx_data
          start <= 1;
          state <= s_wait;
        end

        s_wait: begin               // SPI transfer in progress
          if (done)
            state <= s_write;
        end

        s_write: begin              // write_now = 1: both RAMs store what they received
          state <= s_next;
        end

        s_next: begin
          if (addr == depth - 1) begin
            addr <= 0;
            if (slave_idx == 3)
              state <= s_finish;
            else begin
              slave_idx <= slave_idx + 1;
              state     <= s_start;
            end
          end
          else begin
            addr  <= addr + 1;
            state <= s_start;
          end
        end

        s_finish: begin
          finished <= 1;
        end

        default: state <= s_finish;

      endcase
    end
  end

endmodule
