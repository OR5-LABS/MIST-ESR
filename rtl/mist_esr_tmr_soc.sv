// ============================================================================
// mist_esr_tmr_soc.sv — TRIPLE-MODULAR-REDUNDANT (TMR) fault-TOLERANT SoC.
//
// Where the dual-core lockstep SoC only *detects* divergence, TMR *corrects* it:
// three identical MIST-ES cores run the same stream, and a bitwise majority
// voter (a&b)|(a&c)|(b&c) on every core output produces the system output. A
// single faulty core is outvoted on every bit, so memory and retire stay
// correct and the program keeps running through the fault — the basis of
// high-integrity fault tolerance. All three cores are fed the *voted* memory
// data so they share one coherent view.
//
// Reporting: `fault_corrected` pulses when a core disagrees with the majority
// (and it was masked); `fault_core[2:0]` flags the outlier; `uncorrectable`
// (sticky `fault_unc`) asserts if no two cores agree (a second, unmaskable
// fault).
// ============================================================================
`include "three_sipp_esr_pkg.sv"

module mist_esr_tmr_soc
  import three_sipp_esr_pkg::*;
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
  output logic              fault_corrected, // pulse: a core was outvoted (masked)
  output logic [2:0]        fault_core,      // which core(s) disagreed with majority
  output logic              uncorrectable,   // pulse: no majority (>=2 faulty)
  output logic              fault_unc,        // sticky uncorrectable
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [XLEN-1:0]   retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val
);
  logic [XLEN-1:0] imem [0:IMEM_WORDS-1];
  logic [XLEN-1:0] dram [0:DRAM_WORDS-1];

  // per-core outputs
  logic [XLEN-1:0] i_addr [0:2];
  logic [XLEN-1:0] d_addr [0:2], d_wdata [0:2];
  logic            d_re [0:2], d_we [0:2];
  logic [3:0]      d_be [0:2];
  logic            rv [0:2], rwe [0:2];
  logic [XLEN-1:0] rpc [0:2], rin [0:2], rval [0:2];
  logic [4:0]      rrd [0:2];

  logic [XLEN-1:0] imem_rdata, dmem_rdata;   // voted memory data (shared)

  // three explicit instances (explicit names keep fault-injection paths simple)
  mist_es_core u_core0 (
    .clk(clk), .rst(rst), .imem_addr(i_addr[0]), .imem_rdata(imem_rdata),
    .dmem_addr(d_addr[0]), .dmem_re(d_re[0]), .dmem_we(d_we[0]), .dmem_be(d_be[0]),
    .dmem_wdata(d_wdata[0]), .dmem_rdata(dmem_rdata),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0), .mem_stall(1'b0),
    .retire_valid(rv[0]), .retire_pc(rpc[0]), .retire_instr(rin[0]),
    .retire_rd_we(rwe[0]), .retire_rd(rrd[0]), .retire_rd_val(rval[0]));
  mist_es_core u_core1 (
    .clk(clk), .rst(rst), .imem_addr(i_addr[1]), .imem_rdata(imem_rdata),
    .dmem_addr(d_addr[1]), .dmem_re(d_re[1]), .dmem_we(d_we[1]), .dmem_be(d_be[1]),
    .dmem_wdata(d_wdata[1]), .dmem_rdata(dmem_rdata),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0), .mem_stall(1'b0),
    .retire_valid(rv[1]), .retire_pc(rpc[1]), .retire_instr(rin[1]),
    .retire_rd_we(rwe[1]), .retire_rd(rrd[1]), .retire_rd_val(rval[1]));
  mist_es_core u_core2 (
    .clk(clk), .rst(rst), .imem_addr(i_addr[2]), .imem_rdata(imem_rdata),
    .dmem_addr(d_addr[2]), .dmem_re(d_re[2]), .dmem_we(d_we[2]), .dmem_be(d_be[2]),
    .dmem_wdata(d_wdata[2]), .dmem_rdata(dmem_rdata),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0), .mem_stall(1'b0),
    .retire_valid(rv[2]), .retire_pc(rpc[2]), .retire_instr(rin[2]),
    .retire_rd_we(rwe[2]), .retire_rd(rrd[2]), .retire_rd_val(rval[2]));

  // ---- bitwise majority voters (mask any single faulty core, per bit) ------
  `define MAJ3(a,b,c) (((a)&(b)) | ((a)&(c)) | ((b)&(c)))
  wire [XLEN-1:0] v_i_addr = `MAJ3(i_addr[0], i_addr[1], i_addr[2]);
  wire [XLEN-1:0] v_d_addr = `MAJ3(d_addr[0], d_addr[1], d_addr[2]);
  wire            v_d_re   = `MAJ3(d_re[0],   d_re[1],   d_re[2]);
  wire            v_d_we   = `MAJ3(d_we[0],   d_we[1],   d_we[2]);
  wire [3:0]      v_d_be   = `MAJ3(d_be[0],   d_be[1],   d_be[2]);
  wire [XLEN-1:0] v_d_wd   = `MAJ3(d_wdata[0],d_wdata[1],d_wdata[2]);
  wire            v_rv     = `MAJ3(rv[0],  rv[1],  rv[2]);
  wire            v_rwe    = `MAJ3(rwe[0], rwe[1], rwe[2]);
  wire [4:0]      v_rrd    = `MAJ3(rrd[0], rrd[1], rrd[2]);
  wire [XLEN-1:0] v_rpc    = `MAJ3(rpc[0], rpc[1], rpc[2]);
  wire [XLEN-1:0] v_rin    = `MAJ3(rin[0], rin[1], rin[2]);
  wire [XLEN-1:0] v_rval   = `MAJ3(rval[0],rval[1],rval[2]);

  // ---- agreement / fault reporting -----------------------------------------
  // exact pairwise equality of the full observable output set
  // (continuous assigns so every core-output change is in the sensitivity).
  wire ok01 = (i_addr[0]==i_addr[1]) && (d_addr[0]==d_addr[1]) && (d_re[0]==d_re[1]) &&
              (d_we[0]==d_we[1]) && (d_be[0]==d_be[1]) && (d_wdata[0]==d_wdata[1]) &&
              (rv[0]==rv[1]) && (rwe[0]==rwe[1]) && (rrd[0]==rrd[1]) &&
              (rpc[0]==rpc[1]) && (rin[0]==rin[1]) && (rval[0]==rval[1]);
  wire ok02 = (i_addr[0]==i_addr[2]) && (d_addr[0]==d_addr[2]) && (d_re[0]==d_re[2]) &&
              (d_we[0]==d_we[2]) && (d_be[0]==d_be[2]) && (d_wdata[0]==d_wdata[2]) &&
              (rv[0]==rv[2]) && (rwe[0]==rwe[2]) && (rrd[0]==rrd[2]) &&
              (rpc[0]==rpc[2]) && (rin[0]==rin[2]) && (rval[0]==rval[2]);
  wire ok12 = (i_addr[1]==i_addr[2]) && (d_addr[1]==d_addr[2]) && (d_re[1]==d_re[2]) &&
              (d_we[1]==d_we[2]) && (d_be[1]==d_be[2]) && (d_wdata[1]==d_wdata[2]) &&
              (rv[1]==rv[2]) && (rwe[1]==rwe[2]) && (rrd[1]==rrd[2]) &&
              (rpc[1]==rpc[2]) && (rin[1]==rin[2]) && (rval[1]==rval[2]);

  assign fault_corrected = !rst && !(ok01 && ok02 && ok12) && (ok01 || ok02 || ok12);
  assign uncorrectable   = !rst && !ok01 && !ok02 && !ok12;
  // outlier = the core outside the agreeing pair
  assign fault_core[0] = !rst && !ok01 && !ok02;   // core0 disagrees with 1 and 2
  assign fault_core[1] = !rst && !ok01 && !ok12;   // core1 disagrees with 0 and 2
  assign fault_core[2] = !rst && !ok02 && !ok12;   // core2 disagrees with 0 and 1

  always_ff @(posedge clk) begin
    if (rst) fault_unc <= 1'b0;
    else if (uncorrectable) fault_unc <= 1'b1;
  end

  // ---- voted retire = system retire ----------------------------------------
  assign retire_valid=v_rv; assign retire_pc=v_rpc; assign retire_instr=v_rin;
  assign retire_rd_we=v_rwe; assign retire_rd=v_rrd; assign retire_rd_val=v_rval;

  // ---- memory: driven by the VOTED signals; read data shared to all cores --
  wire [$clog2(IMEM_WORDS)-1:0] imem_idx = v_i_addr[$clog2(IMEM_WORDS)+1:2];
  assign imem_rdata = imem[imem_idx];

  wire in_dram = (v_d_addr >= DRAM_BASE) && (v_d_addr < DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] dram_idx =
        v_d_addr[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  wire in_imem = (v_d_addr < IMEM_WORDS*4);
  wire [$clog2(IMEM_WORDS)-1:0] imem_didx = v_d_addr[$clog2(IMEM_WORDS)+1:2];
  assign dmem_rdata = in_dram ? dram[dram_idx] :
                      in_imem ? imem[imem_didx] : 32'h0;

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
