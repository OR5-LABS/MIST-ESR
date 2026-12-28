// ============================================================================
// mist_esr_soc.sv — Fault-tolerant LOCKSTEP SoC (Cortex-R
// archetype). Two identical MIST-ES cores execute the same instruction stream
// on identical inputs; a cycle-by-cycle comparator raises `lockstep_err` on any
// divergence of memory or retire behaviour and latches a sticky `fault`.
//
// The checker core (core1) is purely for comparison; only core0 drives memory.
// A single transient that flips a bit in one core is detected immediately —
// the basis of safety-critical dual-core lockstep.
// ============================================================================
`include "mist_es_pkg.sv"

module mist_esr_soc
  import mist_es_pkg::*;
#(
  parameter int unsigned IMEM_WORDS = 8192,
  parameter int unsigned DRAM_WORDS = 8192,
  parameter logic [XLEN-1:0] DRAM_BASE   = 32'h8000_0000,
  parameter logic [XLEN-1:0] TOHOST_ADDR = 32'h2000_0000
)(
  input  logic              clk,
  input  logic              rst,
  output logic [XLEN-1:0]   tohost,
  output logic              tohost_we,
  output logic              lockstep_err,   // pulses on any divergence
  output logic              fault,          // sticky latched error
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [XLEN-1:0]   retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val
);
  logic [XLEN-1:0] imem [0:IMEM_WORDS-1];
  logic [XLEN-1:0] dram [0:DRAM_WORDS-1];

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

  (* dont_touch = "true" *) mist_es_core u_core0 (
    .clk(clk), .rst(rst), .imem_addr(i_addr0), .imem_en(i_en0), .imem_rdata(imem_rdata),
    .dmem_addr(d_addr0), .dmem_re(d_re0), .dmem_we(d_we0), .dmem_be(d_be0),
    .dmem_wdata(d_wdata0), .dmem_rdata(dmem_rdata),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0), .mem_stall(1'b0),
    .retire_valid(rv0), .retire_pc(rpc0), .retire_instr(rin0),
    .retire_rd_we(rwe0), .retire_rd(rrd0), .retire_rd_val(rval0),
    .wr_we(), .wr_rd(), .wr_val(),
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(), .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0),
    .dbg_ar_regno(12'd0), .dbg_ar_wdata(32'd0), .dbg_ar_rdata(), .dbg_ar_done()
  );
  (* dont_touch = "true" *) mist_es_core u_core1 (
    .clk(clk), .rst(rst), .imem_addr(i_addr1), .imem_en(i_en1), .imem_rdata(imem_rdata),
    .dmem_addr(d_addr1), .dmem_re(d_re1), .dmem_we(d_we1), .dmem_be(d_be1),
    .dmem_wdata(d_wdata1), .dmem_rdata(dmem_rdata),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0), .mem_stall(1'b0),
    .retire_valid(rv1), .retire_pc(rpc1), .retire_instr(rin1),
    .retire_rd_we(rwe1), .retire_rd(rrd1), .retire_rd_val(rval1),
    .wr_we(), .wr_rd(), .wr_val(),
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(), .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0),
    .dbg_ar_regno(12'd0), .dbg_ar_wdata(32'd0), .dbg_ar_rdata(), .dbg_ar_done()
  );

  // ---- lockstep comparator -------------------------------------------------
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

  // primary core's retire is the SoC's
  assign retire_valid=rv0; assign retire_pc=rpc0; assign retire_instr=rin0;
  assign retire_rd_we=rwe0; assign retire_rd=rrd0; assign retire_rd_val=rval0;

  // ---- memory (driven by core0) --------------------------------------------
  wire [$clog2(IMEM_WORDS)-1:0] imem_idx = i_addr0[$clog2(IMEM_WORDS)+1:2];
  always_ff @(posedge clk) if (i_en0) imem_rdata <= imem[imem_idx];

  wire in_dram = (d_addr0 >= DRAM_BASE) && (d_addr0 < DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] dram_idx =
        d_addr0[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  wire in_imem = (d_addr0 < IMEM_WORDS*4);
  wire [$clog2(IMEM_WORDS)-1:0] imem_didx = d_addr0[$clog2(IMEM_WORDS)+1:2];
  always_ff @(posedge clk) if (d_re0) dmem_rdata <= in_dram ? dram[dram_idx] :
                      in_imem ? imem[imem_didx] : 32'h0;

  logic tohost_we_r; logic [XLEN-1:0] tohost_r;
  assign tohost = tohost_r; assign tohost_we = tohost_we_r;

  wire [XLEN-1:0] cur_word = dram[dram_idx];
  wire [XLEN-1:0] merged = {
    d_be0[3]?d_wdata0[31:24]:cur_word[31:24], d_be0[2]?d_wdata0[23:16]:cur_word[23:16],
    d_be0[1]?d_wdata0[15:8]:cur_word[15:8],   d_be0[0]?d_wdata0[7:0]:cur_word[7:0] };

  always_ff @(posedge clk) begin
    tohost_we_r <= 1'b0;
    if (d_we0) begin
      if (in_dram) dram[dram_idx] <= merged;
      else if (d_addr0 == TOHOST_ADDR) begin tohost_r <= d_wdata0; tohost_we_r <= 1'b1; end
    end
  end
endmodule
