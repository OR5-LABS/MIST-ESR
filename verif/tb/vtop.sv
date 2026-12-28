// Verification top: the TMR core (three MIST-ES cores, voter, repair) with its memory ports and interrupts.
// The memory and devices are modelled in vtop.cpp.
module vtop #(
  parameter logic [31:0] RESET_PC = 32'h8000_0000
)(
  input  wire        clk, rst,
  output wire [31:0] imem_addr, output wire imem_en, input wire [31:0] imem_rdata,
  output wire [31:0] dmem_addr, output wire dmem_re, dmem_we, output wire [3:0] dmem_be,
  output wire [31:0] dmem_wdata, input wire [31:0] dmem_rdata,
  input  wire        irq_timer, irq_soft, irq_ext,
  output wire        retire_valid, retire_rd_we,
  output wire [31:0] retire_pc, retire_instr, retire_rd_val,
  output wire [4:0]  retire_rd,
  output wire        fault_unc, repairing, output wire [2:0] core_failed
);
  mist_esr_tmr #(.RESET_PC(RESET_PC)) u_tmr (
    .clk, .rst, .imem_addr, .imem_en, .imem_rdata, .dmem_addr, .dmem_re, .dmem_we, .dmem_be, .dmem_wdata, .dmem_rdata,
    .irq_timer, .irq_soft, .irq_ext, .mem_stall(1'b0),
    .fault_corrected(), .fault_core(), .uncorrectable(), .fault_unc, .repairing, .core_failed,
    .retire_valid, .retire_pc, .retire_instr, .retire_rd_we, .retire_rd, .retire_rd_val);
endmodule
