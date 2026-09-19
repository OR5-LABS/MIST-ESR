// ============================================================================
// tb_kavacha_ft_isa.sv — testbench for the official riscv-tests on the
// Kavacha-FT lockstep SoC. Loads one test image into the unified RAM and
// reports exactly one verdict line:
//
//   RESULT: PASS                     tohost==1 and the comparator stayed quiet
//   RESULT: FAIL (lockstep ...)      the two cores diverged
//   RESULT: FAIL (unexpected trap)   the test trapped (tohost==0x1337)
//   RESULT: FAIL (testnum N)         the test itself failed
//   RESULT: TIMEOUT                  no tohost write within +MAXCYC cycles
//
// run_isa.sh treats anything other than "RESULT: PASS" as a failure.
// ============================================================================
`timescale 1ns/1ps
module tb_kavacha_ft_isa;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we, lockstep_err, fault;
  logic rv; logic [31:0] rpc;

  kavacha_ft_isa_soc dut (
    .clk(clk), .rst(rst), .tohost(tohost), .tohost_we(tohost_we),
    .lockstep_err(lockstep_err), .fault(fault),
    .retire_valid(rv), .retire_pc(rpc)
  );

  string hexf; integer i, cyc = 0, maxcyc = 400000, err_cyc = -1;

  initial begin
    if (!$value$plusargs("HEX=%s", hexf)) begin
      $display("RESULT: FAIL (no +HEX argument)"); $finish;
    end
    if ($value$plusargs("MAXCYC=%d", maxcyc)) ;
    for (i = 0; i < 16384; i = i + 1) dut.ram[i] = 32'h0;
    $readmemh(hexf, dut.ram);
    rst = 1; repeat (4) @(posedge clk); rst = 0;
  end

  always @(posedge clk) begin
    if (!rst) begin
      cyc <= cyc + 1;
      if (lockstep_err && err_cyc < 0) err_cyc <= cyc;
    end
    if (tohost_we) begin
      if (fault)                    $display("RESULT: FAIL (lockstep divergence at cycle %0d)", err_cyc);
      else if (tohost == 32'd1)     $display("RESULT: PASS");
      else if (tohost == 32'h1337)  $display("RESULT: FAIL (unexpected trap)");
      else                          $display("RESULT: FAIL (testnum %0d)", tohost >> 1);
      $finish;
    end
    if (!rst && fault && tohost_we !== 1'b1 && cyc > err_cyc + 8) begin
      // divergence without any tohost write: report it and stop immediately
      $display("RESULT: FAIL (lockstep divergence at cycle %0d)", err_cyc);
      $finish;
    end
    if (cyc > maxcyc) begin $display("RESULT: TIMEOUT"); $finish; end
  end
endmodule
