`timescale 1ns/1ps

module tb_spi_master;

  parameter data_width = 8;
  parameter cpol       = 0;
  parameter cpha       = 0;
  parameter clk_div    = 4;
  parameter num_slaves = 4;

  localparam [num_slaves-1:0] all_ones = {num_slaves{1'b1}};
  localparam [0:0]            sclk_idle = cpol;
  localparam integer          timeout_cycles = 4 * (2 * data_width * clk_div + 20);

  reg                          clk, rst_n, start;
  reg  [$clog2(num_slaves)-1:0] slave_sel;
  reg  [data_width-1:0]        tx_data;
  wire [data_width-1:0]        rx_data;
  wire                         busy, done, sclk, mosi;
  wire [num_slaves-1:0]        cs_n;
  wire                         miso;

  spi_master #(
    .data_width(data_width), .cpol(cpol), .cpha(cpha),
    .clk_div(clk_div), .num_slaves(num_slaves)
  ) dut (
    .clk(clk), .rst_n(rst_n), .start(start), .slave_sel(slave_sel),
    .tx_data(tx_data), .rx_data(rx_data), .busy(busy), .done(done),
    .sclk(sclk), .mosi(mosi), .cs_n(cs_n), .miso(miso)
  );

  // clock: 100 MHz
  initial clk = 0;
  always #5 clk = ~clk;

 
  reg  [data_width-1:0] slave_word;
  reg  [data_width-1:0] model_rx;
  integer               model_edges, model_samples, model_idx;
  reg                   miso_r;
  wire                  any_sel = (cs_n != all_ones);

  assign miso = (any_sel === 1'b1) ? miso_r : 1'bz;

  always @(posedge any_sel) begin
    model_edges   = 0;
    model_samples = 0;
    model_idx     = 0;
    model_rx      = 0;
    miso_r        = slave_word[data_width-1];     // bit 7 before any edge
  end

  always @(sclk) begin
    if (any_sel === 1'b1) begin
      model_edges = model_edges + 1;
      // cpha=0: odd edges sample / cpha=1: even edges sample
      if (((model_edges % 2) == 1) == (cpha == 0)) begin
        model_rx      = {model_rx[data_width-2:0], mosi};
        model_samples = model_samples + 1;
      end
      else if (!(cpha == 1 && model_edges == 1)) begin
        model_idx = model_idx + 1;
        if (model_idx < data_width)
          miso_r = slave_word[data_width-1-model_idx];
      end
    end
  end

  
  integer pass_count, fail_count, mon_errors, done_count;

  always @(posedge done) done_count = done_count + 1;

  function one_low;
    input [num_slaves-1:0] v;
    integer k, zeros;
    begin
      zeros = 0;
      for (k = 0; k < num_slaves; k = k + 1)
        if (v[k] === 1'b0) zeros = zeros + 1;
      one_low = (zeros == 1) && ((^v) !== 1'bx);
    end
  endfunction

  always @(posedge clk) begin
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

  
  reg                   got_done, last_ok, poke;
  reg  [data_width-1:0] exp_m, exp_s;
  reg  [num_slaves-1:0] exp_cs;
  integer               done_before;

  task report;
    input [8*48:1] name;
    input          ok;
    begin
      if (ok) begin
        pass_count = pass_count + 1;
        $display("PASS: %0s", name);
      end
      else begin
        fail_count = fail_count + 1;
        $display("FAIL: %0s", name);
      end
    end
  endtask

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

  // one full transfer + all checks; result in last_ok
  task do_transfer;
    input integer sel;
    input [31:0]  mtx;
    input [31:0]  stx;
    begin
      last_ok     = 1;
      exp_m       = mtx[data_width-1:0];
      exp_s       = stx[data_width-1:0];
      exp_cs      = all_ones;
      exp_cs[sel] = 1'b0;
      done_before = done_count;

      @(negedge clk);
      slave_word = exp_s;
      slave_sel  = sel;
      tx_data    = exp_m;
      start      = 1'b1;
      @(negedge clk);
      start      = 1'b0;

      repeat (2) @(posedge clk);
      if (cs_n !== exp_cs) begin
        last_ok = 0;
        $display("  cs_n=%b expected %b during frame", cs_n, exp_cs);
      end

      if (poke) begin                       // start while busy
        repeat (data_width * clk_div) @(posedge clk);
        @(negedge clk);
        slave_sel = (sel + 1) % num_slaves;
        tx_data   = ~exp_m;
        start     = 1'b1;
        @(negedge clk);
        start     = 1'b0;
      end

      wait_done;

      if (!got_done) begin
        last_ok = 0;
        $display("  TIMEOUT waiting for done");
      end
      else begin
        if (rx_data !== exp_s) begin
          last_ok = 0;
          $display("  master rx_data=%h expected %h", rx_data, exp_s);
        end
        if (model_rx !== exp_m) begin
          last_ok = 0;
          $display("  slave model got %h, master sent %h", model_rx, exp_m);
        end
        if (model_samples != data_width || model_edges != 2*data_width) begin
          last_ok = 0;
          $display("  samples=%0d edges=%0d (expected %0d / %0d)",
                   model_samples, model_edges, data_width, 2*data_width);
        end
        if (busy !== 1'b0 || cs_n !== all_ones || sclk !== sclk_idle) begin
          last_ok = 0;
          $display("  bus not idle at done: busy=%b cs_n=%b sclk=%b", busy, cs_n, sclk);
        end
      end

      repeat (4) @(posedge clk);
      if (done_count != done_before + 1) begin
        last_ok = 0;
        $display("  done pulsed %0d times (expected 1)", done_count - done_before);
      end
    end
  endtask

  
  reg ok;

  initial begin
    pass_count = 0; fail_count = 0; mon_errors = 0; done_count = 0;
    poke = 0; slave_word = 0; start = 0; slave_sel = 0; tx_data = 0;
    rst_n = 0;
    repeat (5) @(posedge clk);
    @(negedge clk) rst_n = 1;
    repeat (3) @(posedge clk);

    $display("=== tb_spi_master: data_width=%0d cpol=%0d cpha=%0d clk_div=%0d ===",
             data_width, cpol, cpha, clk_div);

    // T01 reset / idle
    report("T01 reset / idle",
           busy === 1'b0 && done === 1'b0 && sclk === sclk_idle &&
           cs_n === all_ones && rx_data === 0);

    // T02 - T05 select each slave
    do_transfer(0, 32'h6C6C6C6C, 32'hB2B2B2B2);
    report("T02 select slave 0", last_ok);
    do_transfer(1, 32'h93939393, 32'hD7D7D7D7);
    report("T03 select slave 1", last_ok);
    do_transfer(2, 32'h2B2B2B2B, 32'h4E4E4E4E);
    report("T04 select slave 2", last_ok);
    do_transfer(3, 32'hE4E4E4E4, 32'h1D1D1D1D);
    report("T05 select slave 3", last_ok);

    // T06 distinct patterns
    ok = 1;
    do_transfer(0, 32'hA5A5A5A5, 32'h3C3C3C3C); ok = ok & last_ok;
    do_transfer(1, 32'h3C3C3C3C, 32'h96969696); ok = ok & last_ok;
    do_transfer(2, 32'h96969696, 32'hE1E1E1E1); ok = ok & last_ok;
    do_transfer(3, 32'hE1E1E1E1, 32'hA5A5A5A5); ok = ok & last_ok;
    report("T06 distinct data patterns", ok);

    // T07 all-zero / all-one
    ok = 1;
    do_transfer(0, 32'h00000000, 32'hFFFFFFFF); ok = ok & last_ok;
    do_transfer(1, 32'hFFFFFFFF, 32'h00000000); ok = ok & last_ok;
    do_transfer(2, 32'hFFFFFFFF, 32'hFFFFFFFF); ok = ok & last_ok;
    do_transfer(3, 32'h00000000, 32'h00000000); ok = ok & last_ok;
    report("T07 all-zero / all-one", ok);

    // T08 alternating bits
    ok = 1;
    do_transfer(0, 32'hAAAAAAAA, 32'h55555555); ok = ok & last_ok;
    do_transfer(1, 32'h55555555, 32'hAAAAAAAA); ok = ok & last_ok;
    report("T08 alternating bits", ok);

    // T09 back-to-back: same slave twice, then a different slave
    ok = 1;
    do_transfer(1, 32'h12121212, 32'h34343434); ok = ok & last_ok;
    do_transfer(1, 32'h56565656, 32'h78787878); ok = ok & last_ok;
    do_transfer(3, 32'h9A9A9A9A, 32'hBCBCBCBC); ok = ok & last_ok;
    report("T09 back-to-back frames", ok);

    // T10 start while busy (second start must be ignored)
    poke = 1;
    do_transfer(0, 32'h5A5A5A5A, 32'hC3C3C3C3);
    poke = 0;
    report("T10 start while busy ignored", last_ok);

    // T11 reset during transfer
    @(negedge clk);
    slave_word = 32'hF0F0F0F0; slave_sel = 1; tx_data = 32'h0F0F0F0F; start = 1;
    @(negedge clk);
    start = 0;
    repeat ((data_width * clk_div) / 2 + 3) @(posedge clk);
    @(negedge clk) rst_n = 0;
    @(posedge clk); #1;
    ok = (busy === 1'b0) && (sclk === sclk_idle) && (cs_n === all_ones) && (done === 1'b0);
    @(negedge clk) rst_n = 1;
    repeat (2) @(posedge clk);
    do_transfer(2, 32'hDEADBEEF, 32'hCAFEF00D);   // must work after the abort
    report("T11 reset during transfer", ok & last_ok);

    report("bus monitor (cs_n one-low, idle levels)", mon_errors == 0);

    $display("=== SUMMARY data_width=%0d cpol=%0d cpha=%0d : %0d passed, %0d failed ===",
             data_width, cpol, cpha, pass_count, fail_count);
    if (fail_count == 0) $display("ALL TESTS PASSED");
    else                 $display("SOME TESTS FAILED");
    $finish;
  end

  // global watchdog
  initial begin
    #50_000_000;
    $display("GLOBAL TIMEOUT");
    $finish;
  end

endmodule