// ============================================================================
// mist_esr_tmr_soc.sv — the TMR core (mist_esr_tmr.sv) with memories.
//
// All memory writes come from the voted outputs; each core reads
// instructions and data through ports of its own. The memories themselves are not protected.
// ============================================================================
`include "mist_es_pkg.sv"

module mist_esr_tmr_soc
  import mist_es_pkg::*;
#(
  parameter int unsigned IMEM_WORDS = 8192,
  parameter int unsigned DRAM_WORDS = 8192,
  parameter logic [XLEN-1:0] DRAM_BASE   = 32'h8000_0000,
  parameter logic [XLEN-1:0] TOHOST_ADDR = 32'h2000_0000,
  parameter int              SCRUB       = 1 << 20
)(
  input  logic              clk,
  input  logic              rst,
  output logic [XLEN-1:0]   tohost,
  output logic              tohost_we,
  output logic              fault_corrected, // pulse: a core was outvoted (masked)
  output logic [2:0]        fault_core,      // which core(s) disagreed with majority
  output logic              uncorrectable,   // pulse: no majority (>=2 faulty)
  output logic              fault_unc,        // sticky uncorrectable
  output logic              repairing,        // cores stopped, registers being repaired
  output logic [2:0]        core_failed,      // sticky: core given up after repeated repairs
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [XLEN-1:0]   retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val
);
  logic [XLEN-1:0] imem [0:IMEM_WORDS-1];
  logic [XLEN-1:0] dram [0:DRAM_WORDS-1];

  logic [2:0][XLEN-1:0] i_addr, d_addr, imem_rdata, dmem_rdata;
  logic [2:0]      i_en, d_re;
  logic [XLEN-1:0] v_d_addr, v_d_wd;
  logic            v_d_we;
  logic [3:0]      v_d_be;

  mist_esr_tmr #(.SCRUB(SCRUB)) u_tmr (
    .clk(clk), .rst(rst), .imem_addr(), .imem_en(), .core_imem_addr(i_addr), .core_imem_en(i_en), .core_dmem_addr(d_addr), .core_dmem_re(d_re), .imem_rdata(imem_rdata),
    .dmem_addr(v_d_addr), .dmem_re(), .dmem_we(v_d_we), .dmem_be(v_d_be), .dmem_wdata(v_d_wd), .dmem_rdata(dmem_rdata),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0), .mem_stall(1'b0),
    .fault_corrected(fault_corrected), .fault_core(fault_core), .uncorrectable(uncorrectable), .fault_unc(fault_unc),
    .repairing(repairing), .core_failed(core_failed), .retire_valid(retire_valid), .retire_pc(retire_pc),
    .retire_instr(retire_instr), .retire_rd_we(retire_rd_we), .retire_rd(retire_rd), .retire_rd_val(retire_rd_val)
  );

  // ---- memory: driven by the VOTED signals; read data shared to all cores --
  // one read port for each core; in hardware these are three copies of each memory
  always_ff @(posedge clk)
    for (int k = 0; k < 3; k++) begin
      if (i_en[k]) imem_rdata[k] <= imem[i_addr[k][$clog2(IMEM_WORDS)+1:2]];
      if (d_re[k]) dmem_rdata[k] <= (d_addr[k] >= DRAM_BASE && d_addr[k] < DRAM_BASE + DRAM_WORDS*4) ? dram[d_addr[k][$clog2(DRAM_WORDS)+1:2]] :
                                    (d_addr[k] < IMEM_WORDS*4) ? imem[d_addr[k][$clog2(IMEM_WORDS)+1:2]] : 32'h0;
    end
  // the voted writes go to all copies
  wire in_dram = (v_d_addr >= DRAM_BASE) && (v_d_addr < DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] dram_idx = v_d_addr[$clog2(DRAM_WORDS)+1:2];

  logic tohost_we_r; logic [XLEN-1:0] tohost_r;
  assign tohost = tohost_r; assign tohost_we = tohost_we_r;

  wire [XLEN-1:0] cur_word = dram[dram_idx];
  wire [XLEN-1:0] merged = {
    v_d_be[3]?v_d_wd[31:24]:cur_word[31:24], v_d_be[2]?v_d_wd[23:16]:cur_word[23:16],
    v_d_be[1]?v_d_wd[15:8]:cur_word[15:8],   v_d_be[0]?v_d_wd[7:0]:cur_word[7:0] };

  always_ff @(posedge clk) begin
    tohost_we_r <= 1'b0;
    if (v_d_we) begin
      if (in_dram) dram[dram_idx] <= merged;
      else if (v_d_addr == TOHOST_ADDR) begin tohost_r <= v_d_wd; tohost_we_r <= 1'b1; end
    end
  end
endmodule
