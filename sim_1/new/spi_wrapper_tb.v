`timescale 1ns/1ps

module tb_spi_system;

  parameter data_width = 8;
  parameter cpol       = 0;
  parameter cpha       = 0;
  parameter clk_div    = 4;

  localparam [3:0]   all_ones       = 4'b1111;
  localparam [0:0]   sclk_idle      = cpol;
  localparam integer clk_period     = 10;                         // ns
  localparam integer frame_cycles   = 2 * data_width * clk_div + 10;
  localparam integer timeout_cycles = 4 * frame_cycles;

  
  reg                   clk, rst_n, start;
  reg  [1:0]            slave_sel;
  reg  [data_width-1:0] master_tx_data;
  reg  [data_width-1:0] s0_tx, s1_tx, s2_tx, s3_tx;

  wire [data_width-1:0] master_rx_data;
  wire [data_width-1:0] s0_rx, s1_rx, s2_rx, s3_rx;
  wire                  s0_valid, s1_valid, s2_valid, s3_valid;
  wire                  busy, done, sclk, mosi;
  wire [3:0]            cs_n;

  wire [4*data_width-1:0] rx_all = {s3_rx, s2_rx, s1_rx, s0_rx};

  spi_system #(
    .data_width(data_width), .cpol(cpol), .cpha(cpha), .clk_div(clk_div)
  ) dut (
    .clk(clk), .rst_n(rst_n), .start(start), .slave_sel(slave_sel),
    .master_tx_data(master_tx_data), .master_rx_data(master_rx_data),
    .busy(busy), .done(done),
    .slave0_tx_data(s0_tx), .slave1_tx_data(s1_tx),
    .slave2_tx_data(s2_tx), .slave3_tx_data(s3_tx),
    .slave0_rx_data(s0_rx), .slave1_rx_data(s1_rx),
    .slave2_rx_data(s2_rx), .slave3_rx_data(s3_rx),
    .slave0_rx_valid(s0_valid), .slave1_rx_valid(s1_valid),
    .slave2_rx_valid(s2_valid), .slave3_rx_valid(s3_valid),
    .sclk(sclk), .mosi(mosi), .cs_n(cs_n)
  );

  // 100 MHz system clock
  initial clk = 0;
  always #5 clk = ~clk;

  
  integer pass_count, fail_count, mon_errors, edge_errors;
  integer done_count, frames_run, edge_cnt, gap, k;
  time    last_edge;
  reg [3:0] valid_seen;

  always @(posedge done)    done_count = done_count + 1;
  always @(posedge s0_valid) valid_seen[0] = 1'b1;
  always @(posedge s1_valid) valid_seen[1] = 1'b1;
  always @(posedge s2_valid) valid_seen[2] = 1'b1;
  always @(posedge s3_valid) valid_seen[3] = 1'b1;

  // SCLK edge monitor: counts edges and checks the half-period = clk_div cycles
  always @(sclk) begin
    if (rst_n === 1'b1 && cs_n !== all_ones) begin
      edge_cnt = edge_cnt + 1;
      if (edge_cnt > 1 && ($time - last_edge) != clk_div * clk_period)
        edge_errors = edge_errors + 1;
      last_edge = $time;
    end
  end

  function one_low;
    input [3:0] v;
    begin
      one_low = ((^v) !== 1'bx) &&
                (v == 4'b1110 || v == 4'b1101 || v == 4'b1011 || v == 4'b0111);
    end
  endfunction

  // bus monitor: exactly one cs_n low while busy; idle levels otherwise
  always @(negedge clk) begin
    if (rst_n === 1'b1) begin
      if (busy === 1'b1) begin
        if (!one_low(cs_n)) mon_errors = mon_errors + 1;
      end
      else if (busy === 1'b0) begin
        if (cs_n !== all_ones || sclk !== sclk_idle)
          mon_errors = mon_errors + 1;
      end
    end
  end


  function [data_width-1:0] get_tx;
    input [1:0] sel;
    begin
      case (sel)
        2'd0: get_tx = s0_tx;
        2'd1: get_tx = s1_tx;
        2'd2: get_tx = s2_tx;
        default: get_tx = s3_tx;
      endcase
    end
  endfunction

  task set_slaves;
    input [31:0] a, b, c, d;
    begin
      s0_tx = a[data_width-1:0];
      s1_tx = b[data_width-1:0];
      s2_tx = c[data_width-1:0];
      s3_tx = d[data_width-1:0];
    end
  endtask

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

  reg got_done;
  task wait_done;
    integer n;
    begin
      got_done = 0;
      n = 0;
      while (!got_done && n < timeout_cycles) begin
        @(posedge clk);
        if (done) got_done = 1;
        n = n + 1;
      end
    end
  endtask

  reg                     last_ok;
  reg  [data_width-1:0]   exp_m, exp_s;
  reg  [3:0]              exp_cs;
  reg  [4*data_width-1:0] snap;
  integer                 done_before;

  task run_frame;
    input integer sel;
    input [31:0]  mword;
    input         poke;                  // pulse start again in the middle
    begin
      last_ok     = 1;
      exp_m       = mword[data_width-1:0];
      exp_s       = get_tx(sel);
      exp_cs      = all_ones;
      exp_cs[sel] = 1'b0;
      snap        = rx_all;
      done_before = done_count;
      valid_seen  = 4'b0000;
      edge_cnt    = 0;

      @(negedge clk);
      slave_sel      = sel;
      master_tx_data = exp_m;
      start          = 1'b1;
      @(negedge clk);
      start          = 1'b0;
      frames_run     = frames_run + 1;

      repeat (2) @(posedge clk);
      if (cs_n !== exp_cs) begin
        last_ok = 0;
        $display("  cs_n=%b expected %b during frame", cs_n, exp_cs);
      end

      if (poke) begin                    // extra start with other slave and data
        repeat (data_width * clk_div) @(posedge clk);
        @(negedge clk);
        slave_sel      = (sel + 1) % 4;
        master_tx_data = ~exp_m;
        start          = 1'b1;
        @(negedge clk);
        start          = 1'b0;
      end

      wait_done;

      if (!got_done) begin
        last_ok = 0;
        $display("  TIMEOUT waiting for done");
      end
      else begin
        if (master_rx_data !== exp_s) begin
          last_ok = 0;
          $display("  master rx=%h, slave %0d sent %h", master_rx_data, sel, exp_s);
        end
        if (rx_all[sel*data_width +: data_width] !== exp_m) begin
          last_ok = 0;
          $display("  slave %0d rx=%h, master sent %h",
                   sel, rx_all[sel*data_width +: data_width], exp_m);
        end
        if (!valid_seen[sel]) begin
          last_ok = 0;
          $display("  slave %0d never raised rx_valid", sel);
        end
        for (k = 0; k < 4; k = k + 1) begin
          if (k != sel) begin
            if (valid_seen[k]) begin
              last_ok = 0;
              $display("  non-selected slave %0d raised rx_valid", k);
            end
            if (rx_all[k*data_width +: data_width] !== snap[k*data_width +: data_width]) begin
              last_ok = 0;
              $display("  non-selected slave %0d rx_data changed", k);
            end
          end
        end
        if (edge_cnt != 2 * data_width) begin
          last_ok = 0;
          $display("  %0d SCLK edges, expected %0d", edge_cnt, 2 * data_width);
        end
        if (busy !== 1'b0 || cs_n !== all_ones || sclk !== sclk_idle) begin
          last_ok = 0;
          $display("  bus not idle at done: busy=%b cs_n=%b sclk=%b", busy, cs_n, sclk);
        end
      end

      repeat (gap) @(posedge clk);
      if (gap > 0 && (s0_valid | s1_valid | s2_valid | s3_valid)) begin
        last_ok = 0;
        $display("  rx_valid still high after deselect");
      end
      if (done_count != done_before + 1) begin
        last_ok = 0;
        $display("  done pulsed %0d times, expected 1", done_count - done_before);
      end
    end
  endtask


  reg ok, ok2;
  integer dc;

  initial begin
    pass_count = 0; fail_count = 0; mon_errors = 0; edge_errors = 0;
    done_count = 0; frames_run = 0; edge_cnt = 0; gap = 3; last_edge = 0;
    valid_seen = 0; start = 0; slave_sel = 0; master_tx_data = 0;
    set_slaves(0, 0, 0, 0);

    rst_n = 0;
    repeat (5) @(posedge clk);
    @(negedge clk) rst_n = 1;
    repeat (10) @(posedge clk);

    $display("=== tb_spi_system: data_width=%0d cpol=%0d cpha=%0d clk_div=%0d ===",
             data_width, cpol, cpha, clk_div);

    // T01 reset / idle
    report("T01 reset / idle",
           busy === 1'b0 && done === 1'b0 && sclk === sclk_idle &&
           cs_n === all_ones && (s0_valid | s1_valid | s2_valid | s3_valid) === 1'b0);

    // T02 - T05 select each slave in turn
    set_slaves(32'h9D4B21B2, 32'h2A6FC3D7, 32'hF08A164E, 32'h5E72A81D);
    run_frame(0, 32'h1F3A596C, 0);  report("T02 select slave 0", last_ok);
    run_frame(1, 32'h8C5E7293, 0);  report("T03 select slave 1", last_ok);
    run_frame(2, 32'h47D1E02B, 0);  report("T04 select slave 2", last_ok);
    run_frame(3, 32'hB3190CE4, 0);  report("T05 select slave 3", last_ok);

    // T06 distinct data patterns (A5, 3C, 96, E1 in the low byte)
    ok = 1;
    set_slaves(32'hC2B2AE3C, 32'h7F4A7C96, 32'h85EBCAE1, 32'h9E3779A5);
    run_frame(0, 32'h9E3779A5, 0);  ok = ok & last_ok;
    run_frame(1, 32'h7F4A7C3C, 0);  ok = ok & last_ok;
    run_frame(2, 32'hC2B2AE96, 0);  ok = ok & last_ok;
    run_frame(3, 32'h85EBCAE1, 0);  ok = ok & last_ok;
    report("T06 distinct data patterns", ok);

    // T07 all-zero / all-one in both directions
    ok = 1;
    set_slaves(32'hFFFFFFFF, 32'h00000000, 32'hFFFFFFFF, 32'h00000000);
    run_frame(0, 32'h00000000, 0);  ok = ok & last_ok;
    run_frame(1, 32'hFFFFFFFF, 0);  ok = ok & last_ok;
    run_frame(2, 32'hFFFFFFFF, 0);  ok = ok & last_ok;
    run_frame(3, 32'h00000000, 0);  ok = ok & last_ok;
    report("T07 all-zero / all-one", ok);

    // T08 alternating bits
    ok = 1;
    set_slaves(32'hAAAAAAAA, 32'h55555555, 32'hAAAAAAAA, 32'h55555555);
    run_frame(0, 32'h55555555, 0);  ok = ok & last_ok;
    run_frame(1, 32'hAAAAAAAA, 0);  ok = ok & last_ok;
    report("T08 alternating bits", ok);

    // T09 back-to-back frames, no idle gap, new slave words in between
    ok = 1;
    gap = 0;
    set_slaves(32'h12345678, 32'h3456789A, 32'h56789ABC, 32'h789ABCDE);
    run_frame(1, 32'hA1B2C3D4, 0);  ok = ok & last_ok;
    set_slaves(32'h0F1E2D3C, 32'hFEDCBA98, 32'h13579BDF, 32'h2468ACE0);
    run_frame(1, 32'h4D3C2B1A, 0);  ok = ok & last_ok;     // same slave, new word
    run_frame(3, 32'h99887766, 0);  ok = ok & last_ok;     // different slave
    gap = 3;
    repeat (3) @(posedge clk);
    ok = ok & (cs_n === all_ones) & (sclk === sclk_idle);
    report("T09 back-to-back frames", ok);

    // T10 start while busy: the extra request must be ignored
    set_slaves(32'hC3C3C3C3, 32'h3C3C3C3C, 32'hA1B2C3D4, 32'h1A2B3C4D);
    dc = done_count;
    run_frame(0, 32'h5AC3A55A, 1);
    ok = last_ok;
    repeat (frame_cycles) @(posedge clk);                  // no second frame may follow
    ok = ok & (busy === 1'b0) & (done_count == dc + 1) & (cs_n === all_ones);
    report("T10 start while busy ignored", ok);

    // T11 reset during a transfer
    set_slaves(32'hF0F0F0F0, 32'h0F0F0F0F, 32'h33CC33CC, 32'hCC33CC33);
    valid_seen = 4'b0000;
    edge_cnt   = 0;
    @(negedge clk);
    slave_sel = 2'd1;  master_tx_data = 32'hDEADBEEF;  start = 1'b1;
    @(negedge clk);
    start = 1'b0;
    repeat (data_width * clk_div) @(posedge clk);          // about half way
    @(negedge clk);
    ok = (busy === 1'b1);                                  // really in the middle
    rst_n = 1'b0;
    #2;
    ok = ok & (busy === 1'b0) & (sclk === sclk_idle) & (cs_n === all_ones) &
         (done === 1'b0) & (valid_seen === 4'b0000) &
         ((s0_valid | s1_valid | s2_valid | s3_valid) === 1'b0);
    repeat (2) @(posedge clk);
    @(negedge clk) rst_n = 1'b1;
    repeat (3) @(posedge clk);
    run_frame(2, 32'hCAFEF00D, 0);                         // must work after the abort
    report("T11 reset during transfer", ok & last_ok);

    // global checks
    report("bus monitor (one cs_n low, idle levels)", mon_errors == 0);
    report("SCLK half-period = clk_div cycles", edge_errors == 0);
    report("done pulses = completed frames", done_count == frames_run);

    $display("=== SUMMARY data_width=%0d cpol=%0d cpha=%0d : %0d passed, %0d failed ===",
             data_width, cpol, cpha, pass_count, fail_count);
    if (fail_count == 0) $display("ALL TESTS PASSED");
    else                 $display("SOME TESTS FAILED");
    $finish;
  end

  // global watchdog
  initial begin
    #100_000_000;
    $display("GLOBAL TIMEOUT");
    $finish;
  end

endmodule