`timescale 1ns/1ps

module tb_spi_ram_system;

  parameter data_width = 8;
  parameter cpol       = 0;
  parameter cpha       = 0;
  parameter clk_div    = 4;
  parameter depth      = 4;

  reg  clk, rst_n;
  wire finished;

  spi_ram_system #(
    .data_width(data_width), .cpol(cpol), .cpha(cpha), .clk_div(clk_div), .depth(depth)
  ) dut (
    .clk(clk), .rst_n(rst_n), .finished(finished)
  );

  // 100 MHz clock
  initial clk = 0;
  always #5 clk = ~clk;

  // copy of every RAM before the test
  reg [data_width-1:0] m_before  [0:depth-1];
  reg [data_width-1:0] s0_before [0:depth-1];
  reg [data_width-1:0] s1_before [0:depth-1];
  reg [data_width-1:0] s2_before [0:depth-1];
  reg [data_width-1:0] s3_before [0:depth-1];

  integer i, n, errors;

  task show_rams;
    begin
      $display("  addr   master   slave0   slave1   slave2   slave3");
      for (i = 0; i < depth; i = i + 1)
        $display("   %0d      %h       %h       %h       %h       %h", i,
                 dut.master_ram.mem[i], dut.slave0_ram.mem[i], dut.slave1_ram.mem[i],
                 dut.slave2_ram.mem[i], dut.slave3_ram.mem[i]);
    end
  endtask

  initial begin
    errors = 0;
    rst_n  = 0;
    repeat (3) @(posedge clk);

    for (i = 0; i < depth; i = i + 1) begin
      m_before[i]  = dut.master_ram.mem[i];
      s0_before[i] = dut.slave0_ram.mem[i];
      s1_before[i] = dut.slave1_ram.mem[i];
      s2_before[i] = dut.slave2_ram.mem[i];
      s3_before[i] = dut.slave3_ram.mem[i];
    end

    $display("=== RAM test: data_width=%0d cpol=%0d cpha=%0d depth=%0d ===",
             data_width, cpol, cpha, depth);
    $display("RAM contents BEFORE:");
    show_rams;

    @(negedge clk) rst_n = 1;

    // wait for all 4 x depth transfers (with a timeout)
    n = 0;
    while (!finished && n < 100000) begin
      @(posedge clk);
      n = n + 1;
    end

    $display("RAM contents AFTER (master <-> slave0, slave1, slave2, slave3 in turn):");
    show_rams;

    // four swaps in a row rotate the data:
    // master gets old slave3, slave0 gets old master, slave1 gets old slave0, ...
    for (i = 0; i < depth; i = i + 1) begin
      if (dut.master_ram.mem[i] !== s3_before[i]) errors = errors + 1;
      if (dut.slave0_ram.mem[i] !== m_before[i])  errors = errors + 1;
      if (dut.slave1_ram.mem[i] !== s0_before[i]) errors = errors + 1;
      if (dut.slave2_ram.mem[i] !== s1_before[i]) errors = errors + 1;
      if (dut.slave3_ram.mem[i] !== s2_before[i]) errors = errors + 1;
    end

    if (!finished)
      $display("FAIL: the controller never finished");
    else if (errors == 0)
      $display("PASS: data rotated master -> slave0 -> slave1 -> slave2 -> slave3 -> master");
    else
      $display("FAIL: %0d RAM words are wrong", errors);

    $finish;
  end

endmodule
