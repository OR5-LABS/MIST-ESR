// ============================================================================
// tb_kavacha_ft.sv — Lockstep testbench.
//   +INJECT absent : PASS requires tohost==1 AND that the dual-core comparator
//                    never flagged a fault.
//   +INJECT=1      : a fault is forced into the checker core, so PASS requires
//                    the comparator to DETECT it. Reaching tohost with the
//                    comparator still quiet means the injected fault went
//                    unnoticed, which is a FAIL.
// Either way the last verdict line is "[TB] PASS ..." or "[TB] FAIL ..." and
// build.sh turns that into the script's exit code.
// ============================================================================
`timescale 1ns/1ps
module tb_kavacha_ft;
  logic clk=0; always #5 clk=~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we, lockstep_err, fault;
  logic rv, rwe; logic [31:0] rpc, rin, rval; logic [4:0] rrd;

  kavacha_ft_soc dut (
    .clk(clk), .rst(rst), .tohost(tohost), .tohost_we(tohost_we),
    .lockstep_err(lockstep_err), .fault(fault),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rin),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval)
  );

  string imem_file; integer i, cycle=0, inject=0;
  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin $display("FATAL no +IMEM"); $finish; end
    if ($value$plusargs("INJECT=%d", inject)) ;
    for (i=0;i<8192;i=i+1) begin dut.imem[i]=32'h13; dut.dram[i]=0; end
    $display("[TB] Loading IMEM: %s", imem_file);
    $readmemh(imem_file, dut.imem);
    rst=1; repeat(4) @(posedge clk); rst=0; $display("[TB] Reset released");
  end

  // Fault-injection: corrupt the checker core's PC mid-run; the comparator
  // must catch it. (Demonstrates detection, not just clean agreement.)
  always @(posedge clk) begin
    if (inject && cycle == 60) begin
      $display("[TB] Injecting fault into core1 at cycle %0d", cycle);
      force dut.u_core1.pc = 32'hDEAD_BEEF;
    end
  end

  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (!rst && fault) begin
      $display("[TB] lockstep divergence detected at cycle %0d", cycle);
      if (inject) $display("[TB] PASS — injected fault detected by the comparator");
      else        $display("[TB] FAIL — unexpected lockstep divergence");
      $finish;
    end
    if (tohost_we) begin
      $display("[TB] tohost write: 0x%08x at cycle %0d (fault=%0b)", tohost, cycle, fault);
      if (inject)                  $display("[TB] FAIL — injected fault was not detected");
      else if (tohost==32'd1)      $display("[TB] PASS — result correct, lockstep clean");
      else                         $display("[TB] FAIL — wrong tohost value");
      $finish;
    end
    if (cycle > 200000) begin $display("[TB] FAIL — TIMEOUT"); $finish; end
  end
endmodule
