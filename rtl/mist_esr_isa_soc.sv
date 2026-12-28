// ============================================================================
// mist_esr_isa_soc.sv — LOCKSTEP SoC used by run_isa.sh to run the official
// riscv-tests on MIST-ESR.
//
// Same dual-core lockstep arrangement as mist_esr_soc.sv (two identical
// MIST-ES cores, cycle-by-cycle comparator, sticky `fault`); the only
// difference is the memory map: one unified read/write RAM at 0x8000_0000
// holding code and data together, which is what the riscv-tests environment
// expects (see third_party/compliance/env/link.ld). Reset vector = 0x8000_0000
// and the tohost watch stays at 0x2000_0000.
// ============================================================================
`include "mist_es_pkg.sv"

module mist_esr_isa_soc
  import mist_es_pkg::*;
#(
  parameter int unsigned RAM_WORDS = 16384,                 // 64 KB
  parameter logic [XLEN-1:0] BASE        = 32'h8000_0000,
  parameter logic [XLEN-1:0] TOHOST_ADDR = 32'h2000_0000
)(
  input  logic              clk,
  input  logic              rst,
  output logic [XLEN-1:0]   tohost,
  output logic              tohost_we,
  output logic              lockstep_err,   // pulses on any divergence
  output logic              fault,          // sticky latched error
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc
);
  localparam int AW = $clog2(RAM_WORDS);
  logic [XLEN-1:0] ram [0:RAM_WORDS-1];

  // ---- core 0 (primary) and core 1 (checker) -------------------------------
  logic [XLEN-1:0] i_addr0, i_addr1, imem_rdata;
  logic [XLEN-1:0] d_addr0, d_wdata0, dmem_rdata;
  logic            d_re0, d_we0;  logic [3:0] d_be0;
  logic [XLEN-1:0] d_addr1, d_wdata1;
  logic            d_re1, d_we1;  logic [3:0] d_be1;

  logic            i_en0, i_en1;
  logic            rv0, rv1, rwe0, rwe1;
  logic [XLEN-1:0] rpc0, rpc1, rin0, rin1, rval0, rval1;
  logic [4:0]      rrd0, rrd1;

  (* dont_touch = "true" *) mist_es_core #(.RESET_PC(BASE)) u_core0 (
    .clk(clk), .rst(rst), .imem_addr(i_addr0), .imem_en(i_en0), .imem_rdata(imem_rdata),
    .dmem_addr(d_addr0), .dmem_re(d_re0), .dmem_we(d_we0), .dmem_be(d_be0),
    .dmem_wdata(d_wdata0), .dmem_rdata(dmem_rdata),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0), .mem_stall(1'b0),
    .retire_valid(rv0), .retire_pc(rpc0), .retire_instr(rin0),
    .retire_rd_we(rwe0), .retire_rd(rrd0), .retire_rd_val(rval0),
    .wr_we(), .wr_rd(), .wr_val(),
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(),
    .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0),
    .dbg_ar_regno(12'd0), .dbg_ar_wdata(32'd0), .dbg_ar_rdata(), .dbg_ar_done()
  );
  (* dont_touch = "true" *) mist_es_core #(.RESET_PC(BASE)) u_core1 (
    .clk(clk), .rst(rst), .imem_addr(i_addr1), .imem_en(i_en1), .imem_rdata(imem_rdata),
    .dmem_addr(d_addr1), .dmem_re(d_re1), .dmem_we(d_we1), .dmem_be(d_be1),
    .dmem_wdata(d_wdata1), .dmem_rdata(dmem_rdata),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0), .mem_stall(1'b0),
    .retire_valid(rv1), .retire_pc(rpc1), .retire_instr(rin1),
    .retire_rd_we(rwe1), .retire_rd(rrd1), .retire_rd_val(rval1),
    .wr_we(), .wr_rd(), .wr_val(),
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(),
    .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0),
    .dbg_ar_regno(12'd0), .dbg_ar_wdata(32'd0), .dbg_ar_rdata(), .dbg_ar_done()
  );

  // ---- lockstep comparator (identical to mist_esr_soc.sv) ----------------
  // Addresses, data and results count only while they are used.
  wire req0 = d_re0 | d_we0;
  assign lockstep_err = !rst && (
      (i_en0 != i_en1) || (d_re0 != d_re1) || (d_we0 != d_we1) || (rv0 != rv1) ||
      (i_en0 && i_addr0 != i_addr1) || (req0 && (d_addr0 != d_addr1 || d_be0 != d_be1)) || (d_we0 && d_wdata0 != d_wdata1) ||
      (rv0 && (rpc0 != rpc1 || rin0 != rin1 || rwe0 != rwe1)) || (rv0 && rwe0 && (rrd0 != rrd1 || rval0 != rval1)));

  always_ff @(posedge clk) begin
    if (rst) fault <= 1'b0;
    else if (lockstep_err) fault <= 1'b1;
  end

  assign retire_valid = rv0;
  assign retire_pc    = rpc0;

  // ---- unified memory (driven by core0) ------------------------------------
  // BASE is 64 KB-aligned, so the low address bits index the RAM directly.
  wire [AW-1:0] iidx = i_addr0[AW+1:2];
  wire [AW-1:0] didx = d_addr0[AW+1:2];
  wire in_ram = (d_addr0[31:16] == BASE[31:16]);

  always_ff @(posedge clk) if (i_en0) imem_rdata <= ram[iidx];
  always_ff @(posedge clk) if (d_re0) dmem_rdata <= in_ram ? ram[didx] : 32'h0;

  logic tohost_we_r; logic [XLEN-1:0] tohost_r;
  assign tohost = tohost_r; assign tohost_we = tohost_we_r;

  wire [XLEN-1:0] cur_word = ram[didx];
  wire [XLEN-1:0] merged = {
    d_be0[3]?d_wdata0[31:24]:cur_word[31:24], d_be0[2]?d_wdata0[23:16]:cur_word[23:16],
    d_be0[1]?d_wdata0[15:8]:cur_word[15:8],   d_be0[0]?d_wdata0[7:0]:cur_word[7:0] };

  always_ff @(posedge clk) begin
    tohost_we_r <= 1'b0;
    if (d_we0) begin
      if (in_ram) ram[didx] <= merged;
      else if (d_addr0 == TOHOST_ADDR) begin tohost_r <= d_wdata0; tohost_we_r <= 1'b1; end
    end
  end
endmodule
