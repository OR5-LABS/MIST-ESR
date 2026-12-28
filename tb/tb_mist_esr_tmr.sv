// ============================================================================
// tb_mist_esr_tmr.sv — TMR testbench. Unlike lockstep (which only detects),
// TMR must CORRECT a single-core fault: with a fault forced into core2, the
// voted output must still be right and the program must still PASS.
//   clean  : tohost==1, no fault ever.
//   inject : tohost==1 (corrected!), fault_corrected seen, core2 flagged,
//            never uncorrectable.
// ============================================================================
`timescale 1ns/1ps
module tb_mist_esr_tmr;
  logic clk=0; always #5 clk=~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we;
  logic fault_corrected; logic [2:0] fault_core; logic uncorrectable, fault_unc;
  logic rv, rwe; logic [4:0] rrd; logic [31:0] rpc, rin, rval;

  mist_esr_tmr_soc dut(
    .clk(clk), .rst(rst), .tohost(tohost), .tohost_we(tohost_we),
    .fault_corrected(fault_corrected), .fault_core(fault_core),
    .uncorrectable(uncorrectable), .fault_unc(fault_unc),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rin),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval));

  string imem_file; integer i, cycle=0, inject=0;
  integer saw_corrected=0, saw_core2=0, saw_unc=0;

  initial begin
    if(!$value$plusargs("IMEM=%s",imem_file)) begin $display("FATAL no +IMEM"); $finish; end
    if($value$plusargs("INJECT=%d",inject)) ;
    for(i=0;i<8192;i=i+1) begin dut.imem[i]=32'h13; dut.dram[i]=0; end
    $readmemh(imem_file, dut.imem);
    rst=1; repeat(4) @(posedge clk); #1 rst=0; $display("[TB] Reset released");
  end

  always @(posedge clk) if(!rst) begin
    cycle <= cycle+1;
    // inject a permanent fault into core2's PC mid-run (stays diverged)
    if (inject && cycle==60) begin
      $display("[TB] Injecting permanent fault into core2 PC at cycle %0d", cycle);
      force dut.u_tmr.u_core2.pc = 32'hDEAD_BEEF;
    end
    if (fault_corrected) saw_corrected = 1;
    if (fault_core[2])   saw_core2 = 1;
    if (uncorrectable)   saw_unc = 1;
  end

  always @(posedge clk) begin
    if (tohost_we) begin
      $display("[TB] tohost=0x%08x cyc=%0d  corrected=%0d core2=%0d unc=%0d",
               tohost, cycle, saw_corrected, saw_core2, saw_unc);
      if (!inject) begin
        if (tohost==32'd1 && !saw_corrected && !fault_unc) $display("[TMR] CLEAN: PASS");
        else $display("[TMR] CLEAN: FAIL");
      end else begin
        // fault must have been corrected: right answer despite a faulty core2
        if (tohost==32'd1 && saw_corrected && saw_core2 && !fault_unc)
          $display("[TMR] INJECT: PASS (fault in core2 masked, result correct)");
        else $display("[TMR] INJECT: FAIL");
      end
      $finish;
    end
    if (cycle>200000) begin $display("[TMR] FAIL — TIMEOUT"); $finish; end
  end
endmodule
