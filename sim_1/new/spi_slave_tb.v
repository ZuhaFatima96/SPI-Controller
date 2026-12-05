`timescale 1ns/1ps

module tb_spi_slave;

  parameter data_width = 8;
  parameter cpol       = 0;
  parameter cpha       = 0;

  localparam integer half       = 20;            // ns, half SCLK period
  localparam [0:0]   sclk_idle  = cpol;
  localparam integer full_edges = 2 * data_width;
  localparam integer part_edges = data_width + 3;  // aborted frame

  reg                      sclk, rst_n, mosi;
  reg  [3:0]               cs_n;
  reg  [4*data_width-1:0]  s_tx_flat;
  wire [4*data_width-1:0]  s_rx_flat;
  wire [3:0]               s_rx_valid;
  wire                     miso_bus;            // shared MISO, Z from deselected slaves

  genvar g;
  generate
    for (g = 0; g < 4; g = g + 1) begin : slaves
      spi_slave #(.data_width(data_width), .cpol(cpol), .cpha(cpha)) dut (
        .sclk(sclk), .rst_n(rst_n), .cs_n(cs_n[g]), .mosi(mosi),
        .miso(miso_bus),
        .tx_data(s_tx_flat[g*data_width +: data_width]),
        .rx_data(s_rx_flat[g*data_width +: data_width]),
        .rx_valid(s_rx_valid[g])
      );
    end
  endgenerate

  
  reg     [3:0] valid_seen;
  reg           early_valid;
  integer       m_samples;

  generate
    for (g = 0; g < 4; g = g + 1) begin : mon
      always @(posedge s_rx_valid[g]) begin
        valid_seen[g] = 1'b1;
        if (m_samples != data_width) early_valid = 1'b1;   // valid before last bit
      end
    end
  endgenerate

  
  integer                 m_idx;
  reg  [data_width-1:0]   m_rx;
  reg  [4*data_width-1:0] snap;

  function is_sample_edge;
    input integer i;
    begin
      if (cpha == 0) is_sample_edge = ((i % 2) == 1);
      else           is_sample_edge = ((i % 2) == 0);
    end
  endfunction

  task spi_frame;
    input integer sel;
    input [31:0]  mword;
    input integer n_edges;
    integer i;
    reg [data_width-1:0] w;
    begin
      w           = mword[data_width-1:0];
      m_rx        = 0;
      m_samples   = 0;
      m_idx       = 0;
      valid_seen  = 4'b0000;
      early_valid = 1'b0;
      snap        = s_rx_flat;

      sclk = sclk_idle;
      cs_n = 4'b1111;
      #(half);
      cs_n      = 4'b1111;
      cs_n[sel] = 1'b0;
      mosi      = w[data_width-1];          // bit 7 ready before first edge
      #(half);

      for (i = 1; i <= n_edges; i = i + 1) begin
        sclk = ~sclk;
        if (is_sample_edge(i)) begin
          m_rx      = {m_rx[data_width-2:0], miso_bus};
          m_samples = m_samples + 1;
        end
        else if (!(cpha == 1 && i == 1)) begin
          m_idx = m_idx + 1;
          if (m_idx < data_width) mosi = w[data_width-1-m_idx];
        end
        #(half);
      end

      cs_n = 4'b1111;                       // deselect first, then restore idle SCLK
      #1;
      sclk = sclk_idle;
      #(half);
    end
  endtask

 
  integer pass_count, fail_count, k;
  reg                   last_ok, ok;
  reg  [data_width-1:0] exp_s, exp_m;

  task report;
    input [8*48:1] name;
    input          okk;
    begin
      if (okk) begin
        pass_count = pass_count + 1;
        $display("PASS: %0s", name);
      end
      else begin
        fail_count = fail_count + 1;
        $display("FAIL: %0s", name);
      end
    end
  endtask

  task set_slaves;
    input [31:0] a, b, c, d;
    begin
      s_tx_flat = {d[data_width-1:0], c[data_width-1:0],
                   b[data_width-1:0], a[data_width-1:0]};
    end
  endtask

  task check_frame;
    input integer sel;
    input [31:0]  mword;
    input         full;
    begin
      last_ok = 1;
      exp_m   = mword[data_width-1:0];
      exp_s   = s_tx_flat[sel*data_width +: data_width];

      if (full) begin
        if (m_rx !== exp_s) begin
          last_ok = 0;
          $display("  master model got %h, slave %0d sent %h", m_rx, sel, exp_s);
        end
        if (s_rx_flat[sel*data_width +: data_width] !== exp_m) begin
          last_ok = 0;
          $display("  slave %0d rx_data=%h expected %h", sel,
                   s_rx_flat[sel*data_width +: data_width], exp_m);
        end
        if (!valid_seen[sel]) begin
          last_ok = 0;
          $display("  slave %0d never raised rx_valid", sel);
        end
        if (early_valid) begin
          last_ok = 0;
          $display("  rx_valid rose before the last bit");
        end
      end
      else begin                            // aborted frame
        if (valid_seen[sel]) begin
          last_ok = 0;
          $display("  rx_valid asserted for a partial frame");
        end
        if (s_rx_flat[sel*data_width +: data_width] !== snap[sel*data_width +: data_width]) begin
          last_ok = 0;
          $display("  rx_data changed on a partial frame");
        end
      end

      for (k = 0; k < 4; k = k + 1) begin
        if (k != sel) begin
          if (valid_seen[k]) begin
            last_ok = 0;
            $display("  deselected slave %0d raised rx_valid", k);
          end
          if (s_rx_flat[k*data_width +: data_width] !== snap[k*data_width +: data_width]) begin
            last_ok = 0;
            $display("  deselected slave %0d rx_data changed", k);
          end
        end
      end

      if (s_rx_valid !== 4'b0000) begin
        last_ok = 0;
        $display("  rx_valid still high after deselect");
      end
      if (miso_bus !== 1'bz) begin
        last_ok = 0;
        $display("  miso not Z while all slaves deselected");
      end
    end
  endtask

  task run_frame;
    input integer sel;
    input [31:0]  mword;
    input         full;
    begin
      spi_frame(sel, mword, full ? full_edges : part_edges);
      check_frame(sel, mword, full);
    end
  endtask

  
  initial begin
    pass_count = 0; fail_count = 0;
    early_valid = 0; valid_seen = 0; m_samples = 0;
    sclk = sclk_idle; cs_n = 4'b1111; mosi = 0; s_tx_flat = 0;
    rst_n = 0;
    #100;
    rst_n = 1;
    #100;

    $display("=== tb_spi_slave: data_width=%0d cpol=%0d cpha=%0d ===",
             data_width, cpol, cpha);

    // S01 reset / idle: slaves ignore SCLK while cs_n is high
    set_slaves(32'hB2B2B2B2, 32'hD7D7D7D7, 32'h4E4E4E4E, 32'h1D1D1D1D);
    ok = (miso_bus === 1'bz) && (s_rx_valid === 4'b0000) && (s_rx_flat === 0);
    repeat (4 * data_width) begin
      #(half);
      sclk = ~sclk;
      mosi = ~mosi;
    end
    sclk = sclk_idle;
    #(half);
    ok = ok && (miso_bus === 1'bz) && (s_rx_valid === 4'b0000) &&
         (s_rx_flat === 0) && (valid_seen === 4'b0000);
    report("S01 reset / idle, SCLK ignored when deselected", ok);

    // S02 - S05 each slave selected in turn
    run_frame(0, 32'h6C6C6C6C, 1);  report("S02 select slave 0", last_ok);
    run_frame(1, 32'h93939393, 1);  report("S03 select slave 1", last_ok);
    run_frame(2, 32'h2B2B2B2B, 1);  report("S04 select slave 2", last_ok);
    run_frame(3, 32'hE4E4E4E4, 1);  report("S05 select slave 3", last_ok);

    // S06 distinct patterns
    ok = 1;
    set_slaves(32'h3C3C3C3C, 32'h96969696, 32'hE1E1E1E1, 32'hA5A5A5A5);
    run_frame(0, 32'hA5A5A5A5, 1);  ok = ok & last_ok;
    run_frame(1, 32'h3C3C3C3C, 1);  ok = ok & last_ok;
    run_frame(2, 32'h96969696, 1);  ok = ok & last_ok;
    run_frame(3, 32'hE1E1E1E1, 1);  ok = ok & last_ok;
    report("S06 distinct data patterns", ok);

    // S07 all-zero / all-one
    ok = 1;
    set_slaves(32'hFFFFFFFF, 32'h00000000, 32'hFFFFFFFF, 32'h00000000);
    run_frame(0, 32'h00000000, 1);  ok = ok & last_ok;
    run_frame(1, 32'hFFFFFFFF, 1);  ok = ok & last_ok;
    run_frame(2, 32'hFFFFFFFF, 1);  ok = ok & last_ok;
    run_frame(3, 32'h00000000, 1);  ok = ok & last_ok;
    report("S07 all-zero / all-one", ok);

    // S08 alternating bits
    ok = 1;
    set_slaves(32'hAAAAAAAA, 32'h55555555, 32'hAAAAAAAA, 32'h55555555);
    run_frame(0, 32'h55555555, 1);  ok = ok & last_ok;
    run_frame(1, 32'hAAAAAAAA, 1);  ok = ok & last_ok;
    report("S08 alternating bits", ok);

    // S09 back-to-back, tx_data changed between frames
    ok = 1;
    set_slaves(32'h12121212, 32'h34343434, 32'h56565656, 32'h78787878);
    run_frame(0, 32'h9A9A9A9A, 1);  ok = ok & last_ok;
    set_slaves(32'hBCBCBCBC, 32'hDEDEDEDE, 32'hF0F0F0F0, 32'h0F0F0F0F);
    run_frame(0, 32'h13579BDF, 1);  ok = ok & last_ok;     // must send the NEW word
    run_frame(3, 32'h2468ACE0, 1);  ok = ok & last_ok;
    report("S09 back-to-back frames, new tx_data each frame", ok);

    // S10 aborted frame: no rx_valid, no rx_data change, next frame still works
    ok = 1;
    set_slaves(32'hC3C3C3C3, 32'h3C3C3C3C, 32'hA1A1A1A1, 32'h1A1A1A1A);
    run_frame(1, 32'h5A5A5A5A, 0);  ok = ok & last_ok;
    run_frame(1, 32'h6B6B6B6B, 1);  ok = ok & last_ok;
    report("S10 partial frame not reported, bit counter restarts", ok);

    // S11 reset in the middle of a frame
    set_slaves(32'h11111111, 32'h22222222, 32'h33333333, 32'h44444444);
    sclk = sclk_idle; cs_n = 4'b1111; #(half);
    cs_n = 4'b1101;                         // slave 1 selected
    mosi = 1'b1;
    #(half);
    repeat (5) begin
      sclk = ~sclk;
      #(half);
    end
    rst_n = 0;
    #5;
    ok = (s_rx_valid === 4'b0000) && (s_rx_flat === 0);
    cs_n = 4'b1111;
    #1;
    sclk = sclk_idle;
    #5;
    rst_n = 1;
    #(half);
    run_frame(1, 32'hA7A7A7A7, 1);          // must work after the abort
    report("S11 reset during transfer", ok & last_ok);

    $display("=== SUMMARY data_width=%0d cpol=%0d cpha=%0d : %0d passed, %0d failed ===",
             data_width, cpol, cpha, pass_count, fail_count);
    if (fail_count == 0) $display("ALL TESTS PASSED");
    else                 $display("SOME TESTS FAILED");
    $finish;
  end

endmodule