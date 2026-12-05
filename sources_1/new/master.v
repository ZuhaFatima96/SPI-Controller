`timescale 1ns/1ps

module spi_master #(
  parameter data_width = 8,
  parameter cpol       = 0,
  parameter cpha       = 0,
  parameter clk_div    = 4,
  parameter num_slaves = 4
) (
  input  wire                          clk,
  input  wire                          rst_n,
  input  wire                          start,
  input  wire [$clog2(num_slaves)-1:0] slave_sel,
  input  wire [data_width-1:0]         tx_data,
  output reg  [data_width-1:0]         rx_data,
  output wire                          busy,
  output reg                           done,
  output reg                           sclk,
  output wire                          mosi,
  output reg  [num_slaves-1:0]         cs_n,
  input  wire                          miso
);

  localparam idle     = 2'd0;
  localparam transfer = 2'd1;
  localparam complete = 2'd2;

  localparam total_edges    = 2 * data_width;
  localparam read_on_rising = (cpol == cpha);

  reg [1:0]                     state;
  reg [$clog2(clk_div):0]       clk_count;
  reg [$clog2(total_edges)-1:0] edge_count;
  reg [data_width-1:0]          tx_shift_reg;
  reg [data_width-1:0]          rx_shift_reg;

  wire time_to_toggle = (clk_count == clk_div - 1);
  wire is_rising      = (sclk == 1'b0);
  wire is_read_edge   = (is_rising == read_on_rising);

  assign busy = (state != idle);
  assign mosi = tx_shift_reg[data_width-1];

  initial begin
    if (data_width != 8 && data_width != 16 && data_width != 32) begin
      $display("ERROR: data_width must be 8, 16 or 32");
      $finish;
    end
    if ((cpol != 0 && cpol != 1) || (cpha != 0 && cpha != 1)) begin
      $display("ERROR: cpol and cpha must be 0 or 1");
      $finish;
    end
    if (clk_div < 1) begin
      $display("ERROR: clk_div must be at least 1");
      $finish;
    end
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state        <= idle;
      sclk         <= cpol;
      cs_n         <= {num_slaves{1'b1}};
      done         <= 0;
      clk_count    <= 0;
      edge_count   <= 0;
      tx_shift_reg <= 0;
      rx_shift_reg <= 0;
      rx_data      <= 0;
    end
    else begin
      done <= 0;

      case (state)

        idle: begin
          sclk <= cpol;
          if (start) begin
            tx_shift_reg    <= tx_data;
            cs_n            <= {num_slaves{1'b1}};
            cs_n[slave_sel] <= 0;
            clk_count       <= 0;
            edge_count      <= 0;
            state           <= transfer;
          end
        end

        transfer: begin
          if (time_to_toggle) begin
            clk_count  <= 0;
            sclk       <= ~sclk;
            edge_count <= edge_count + 1;

            if (is_read_edge)
              rx_shift_reg <= {rx_shift_reg[data_width-2:0], miso};
            else if (edge_count != 0)
              tx_shift_reg <= {tx_shift_reg[data_width-2:0], 1'b0};

            if (edge_count == total_edges - 1)
              state <= complete;
          end
          else begin
            clk_count <= clk_count + 1;
          end
        end

        complete: begin
          rx_data <= rx_shift_reg;
          cs_n    <= {num_slaves{1'b1}};
          done    <= 1;
          state   <= idle;
        end

        default: state <= idle;

      endcase
    end
  end

endmodule