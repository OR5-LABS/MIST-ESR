// Verification top: the TMR core (three MIST-ES cores, voter, repair) with its memory ports and interrupts.
// The memory and devices are modelled in vtop.cpp.
module vtop #(
  parameter logic [31:0] RESET_PC = 32'h8000_0000,
  parameter int          SCRUB    = 0
)(
  input  wire        clk, rst,
  output wire [31:0] imem_addr [0:2], output wire [2:0] imem_en, input wire [31:0] imem_rdata [0:2],
  output wire [31:0] core_dmem_addr [0:2], output wire [2:0] core_dmem_re, output wire [31:0] dmem_addr, output wire dmem_we, output wire [3:0] dmem_be,
  output wire [31:0] dmem_wdata, input wire [31:0] dmem_rdata [0:2],
  input  wire        irq_timer, irq_soft, irq_ext,
  output wire        retire_valid, retire_rd_we,
  output wire [31:0] retire_pc, retire_instr, retire_rd_val,
  output wire [4:0]  retire_rd,
  output wire        scrub_on, output wire fault_unc, repairing, output wire [2:0] core_failed
);
  assign scrub_on = SCRUB != 0;
  mist_esr_tmr #(.RESET_PC(RESET_PC), .SCRUB(SCRUB)) u_tmr (
    .clk, .rst, .imem_addr(), .imem_en(), .dmem_re(), .core_imem_addr({imem_addr[2], imem_addr[1], imem_addr[0]}), .core_imem_en(imem_en),
    .core_dmem_addr({core_dmem_addr[2], core_dmem_addr[1], core_dmem_addr[0]}), .core_dmem_re, .imem_rdata({imem_rdata[2], imem_rdata[1], imem_rdata[0]}), .dmem_addr, .dmem_we, .dmem_be, .dmem_wdata, .dmem_rdata({dmem_rdata[2], dmem_rdata[1], dmem_rdata[0]}),
    .irq_timer, .irq_soft, .irq_ext, .mem_stall(1'b0),
    .fault_corrected(), .fault_core(), .uncorrectable(), .fault_unc, .repairing, .core_failed,
    .retire_valid, .retire_pc, .retire_instr, .retire_rd_we, .retire_rd, .retire_rd_val);
endmodule
