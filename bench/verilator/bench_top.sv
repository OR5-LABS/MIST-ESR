// =============================================================================
// bench_top.sv — Benchmark SoC wrapper for Verilator (MIST-ESR Dual Lockstep).
// =============================================================================
`include "three_sipp_esr_pkg.sv"

module bench_top
  import three_sipp_esr_pkg::*;
#(
  parameter int unsigned IMEM_WORDS = 16384,   // 64 KB
  parameter int unsigned DRAM_WORDS = 16384,   // 64 KB
  parameter logic [XLEN-1:0] DRAM_BASE   = 32'h8000_0000,
  parameter logic [XLEN-1:0] TOHOST_ADDR = 32'h2000_0000
)(
  input  logic clk,
  input  logic rst,
  input  logic tck,
  input  logic tms,
  input  logic tdi,
  output logic tdo,
  output logic [XLEN-1:0] tohost,
  output logic            tohost_we,
  output logic            retire_valid,
  output logic [XLEN-1:0] retire_pc
);
  assign tdo = 1'b0;

  logic [XLEN-1:0] imem [0:IMEM_WORDS-1] /* verilator public_flat_rw */;
  logic [XLEN-1:0] dram [0:DRAM_WORDS-1] /* verilator public_flat_rw */;

  // Primary (core0) and checker (core1)
  logic [XLEN-1:0] i_addr0, i_addr1, imem_rdata;
  logic [XLEN-1:0] d_addr0, d_wdata0, dmem_rdata;
  logic            d_re0, d_we0; logic [3:0] d_be0;
  logic [XLEN-1:0] d_addr1, d_wdata1;
  logic            d_re1, d_we1; logic [3:0] d_be1;

  logic            rv0, rv1, rwe0, rwe1;
  logic [XLEN-1:0] rpc0, rpc1, rin0, rin1, rval0, rval1;
  logic [4:0]      rrd0, rrd1;
  logic            lockstep_err, fault;

  mist_es_core #(
    .RESET_PC(32'h0000_0000),
    .SECURE(1'b0)
  ) u_core0 (
    .clk(clk), .rst(rst),
    .imem_addr(i_addr0), .imem_rdata(imem_rdata),
    .dmem_addr(d_addr0), .dmem_re(d_re0), .dmem_we(d_we0), .dmem_be(d_be0),
    .dmem_wdata(d_wdata0), .dmem_rdata(dmem_rdata),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0), .mem_stall(1'b0),
    .retire_valid(rv0), .retire_pc(rpc0), .retire_instr(rin0),
    .retire_rd_we(rwe0), .retire_rd(rrd0), .retire_rd_val(rval0),
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(),
    .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0),
    .dbg_ar_regno(16'd0), .dbg_ar_wdata(32'd0), .dbg_ar_rdata(), .dbg_ar_done()
  );

  mist_es_core #(
    .RESET_PC(32'h0000_0000),
    .SECURE(1'b0)
  ) u_core1 (
    .clk(clk), .rst(rst),
    .imem_addr(i_addr1), .imem_rdata(imem_rdata),
    .dmem_addr(d_addr1), .dmem_re(d_re1), .dmem_we(d_we1), .dmem_be(d_be1),
    .dmem_wdata(d_wdata1), .dmem_rdata(dmem_rdata),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0), .mem_stall(1'b0),
    .retire_valid(rv1), .retire_pc(rpc1), .retire_instr(rin1),
    .retire_rd_we(rwe1), .retire_rd(rrd1), .retire_rd_val(rval1),
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(),
    .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0),
    .dbg_ar_regno(16'd0), .dbg_ar_wdata(32'd0), .dbg_ar_rdata(), .dbg_ar_done()
  );

  // Lockstep comparator
  assign lockstep_err = !rst && (
      (i_addr0 != i_addr1) || (d_addr0 != d_addr1) || (d_re0 != d_re1) ||
      (d_we0 != d_we1) || (d_be0 != d_be1) || (d_wdata0 != d_wdata1) ||
      (rv0 != rv1) || (rpc0 != rpc1) || (rin0 != rin1) || (rwe0 != rwe1) ||
      (rrd0 != rrd1) || (rval0 != rval1));

  always_ff @(posedge clk) begin
    if (rst) fault <= 1'b0;
    else if (lockstep_err) fault <= 1'b1;
  end

  assign retire_valid = rv0;
  assign retire_pc    = rpc0;

  // Memory map (driven by primary core0)
  wire [$clog2(IMEM_WORDS)-1:0] imem_idx = i_addr0[$clog2(IMEM_WORDS)+1:2];
  wire fetch_in_dram = (i_addr0 >= DRAM_BASE) && (i_addr0 < DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] fetch_dram_idx =
        i_addr0[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  assign imem_rdata = fetch_in_dram ? dram[fetch_dram_idx] : imem[imem_idx];

  wire in_dram = (d_addr0 >= DRAM_BASE) && (d_addr0 < DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] dram_idx =
        d_addr0[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  wire in_imem = (d_addr0 < IMEM_WORDS*4);
  wire [$clog2(IMEM_WORDS)-1:0] imem_didx = d_addr0[$clog2(IMEM_WORDS)+1:2];

  wire in_clint = (d_addr0 >= 32'h0200_0000) && (d_addr0 < 32'h0201_0000);
  logic [63:0] mtime;
  logic [63:0] minstret;
  wire [31:0] clint_rdata =
        (d_addr0[15:0] == 16'hBFF0) ? minstret[31:0]  :
        (d_addr0[15:0] == 16'hBFF4) ? minstret[63:32] :
        (d_addr0[15:0] == 16'hBFF8) ? mtime[31:0]     :
        (d_addr0[15:0] == 16'hBFFC) ? mtime[63:32]    : 32'h0;

  assign dmem_rdata = in_dram  ? dram[dram_idx] :
                      in_clint ? clint_rdata :
                      in_imem  ? imem[imem_didx] : 32'h0;

  logic            tohost_we_r;
  logic [XLEN-1:0] tohost_r;
  assign tohost    = tohost_r;
  assign tohost_we = tohost_we_r;

  wire [XLEN-1:0] cur_word = in_dram ? dram[dram_idx] : imem[imem_didx];
  wire [XLEN-1:0] merged_word = {
    d_be0[3] ? d_wdata0[31:24] : cur_word[31:24],
    d_be0[2] ? d_wdata0[23:16] : cur_word[23:16],
    d_be0[1] ? d_wdata0[15:8]  : cur_word[15:8],
    d_be0[0] ? d_wdata0[7:0]   : cur_word[7:0]
  };

  always_ff @(posedge clk) begin
    tohost_we_r <= 1'b0;
    if (rst) begin
      mtime <= 64'd0;
      minstret <= 64'd0;
      tohost_r <= 32'h0;
    end else begin
      mtime <= mtime + 64'd1;
      if (rv0) minstret <= minstret + 64'd1;

      if (d_we0) begin
        if (d_addr0 == TOHOST_ADDR) begin
          tohost_r    <= d_wdata0;
          tohost_we_r <= 1'b1;
        end else if (in_dram) begin
          dram[dram_idx] <= merged_word;
        end else if (in_imem) begin
          imem[imem_didx] <= merged_word;
        end
      end
    end
  end
endmodule
