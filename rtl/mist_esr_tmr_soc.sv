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
// Repair: on a disagreement rtl/mist_esr_repair.sv halts all three cores at the
// next instruction boundary, votes every register and writes the result back to
// all three, then resumes them together (mist_esr_repair.sv has the details).
//
// Reporting: `fault_corrected` pulses when a core disagrees with the majority
// (and it was masked); `fault_core[2:0]` flags the outlier; `repairing` is 1
// while the cores are stopped for a repair; `core_failed[2:0]` marks a core that
// repairs could not bring back; `uncorrectable` (sticky `fault_unc`) asserts if
// no two usable cores agree.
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

  // per-core outputs
  logic [XLEN-1:0] i_addr [0:2];
  logic [XLEN-1:0] d_addr [0:2], d_wdata [0:2];
  logic            d_re [0:2], d_we [0:2];
  logic [3:0]      d_be [0:2];
  logic            rv [0:2], rwe [0:2];
  logic [XLEN-1:0] rpc [0:2], rin [0:2], rval [0:2];
  logic [4:0]      rrd [0:2];

  logic [XLEN-1:0] imem_rdata, dmem_rdata;   // voted memory data (shared)

  // repair port (the debug port of the cores)
  logic            rep_halt, rep_resume, rep_valid, rep_csr;
  logic [2:0]      rep_rst, halted;
  logic [11:0]     rep_regno;
  logic [XLEN-1:0] ar_rdata [0:2];

  // three explicit instances (explicit names keep fault-injection paths simple);
  // dont_touch: synthesis must not merge the copies
  (* dont_touch = "true" *) mist_es_core u_core0 (
    .clk(clk), .rst(rst | rep_rst[0]), .imem_addr(i_addr[0]), .imem_rdata(imem_rdata),
    .dmem_addr(d_addr[0]), .dmem_re(d_re[0]), .dmem_we(d_we[0]), .dmem_be(d_be[0]),
    .dmem_wdata(d_wdata[0]), .dmem_rdata(dmem_rdata),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0), .mem_stall(1'b0), .mem_req(),
    .retire_valid(rv[0]), .retire_pc(rpc[0]), .retire_instr(rin[0]),
    .retire_rd_we(rwe[0]), .retire_rd(rrd[0]), .retire_rd_val(rval[0]),
    .dbg_haltreq(rep_halt), .dbg_resumereq(rep_resume), .dbg_halted(halted[0]),
    .dbg_ar_valid(rep_valid), .dbg_ar_write(rep_valid), .dbg_ar_csr(rep_csr),
    .dbg_ar_regno(rep_regno), .dbg_ar_wdata(rep_wdata), .dbg_ar_rdata(ar_rdata[0]), .dbg_ar_done());
  (* dont_touch = "true" *) mist_es_core u_core1 (
    .clk(clk), .rst(rst | rep_rst[1]), .imem_addr(i_addr[1]), .imem_rdata(imem_rdata),
    .dmem_addr(d_addr[1]), .dmem_re(d_re[1]), .dmem_we(d_we[1]), .dmem_be(d_be[1]),
    .dmem_wdata(d_wdata[1]), .dmem_rdata(dmem_rdata),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0), .mem_stall(1'b0), .mem_req(),
    .retire_valid(rv[1]), .retire_pc(rpc[1]), .retire_instr(rin[1]),
    .retire_rd_we(rwe[1]), .retire_rd(rrd[1]), .retire_rd_val(rval[1]),
    .dbg_haltreq(rep_halt), .dbg_resumereq(rep_resume), .dbg_halted(halted[1]),
    .dbg_ar_valid(rep_valid), .dbg_ar_write(rep_valid), .dbg_ar_csr(rep_csr),
    .dbg_ar_regno(rep_regno), .dbg_ar_wdata(rep_wdata), .dbg_ar_rdata(ar_rdata[1]), .dbg_ar_done());
  (* dont_touch = "true" *) mist_es_core u_core2 (
    .clk(clk), .rst(rst | rep_rst[2]), .imem_addr(i_addr[2]), .imem_rdata(imem_rdata),
    .dmem_addr(d_addr[2]), .dmem_re(d_re[2]), .dmem_we(d_we[2]), .dmem_be(d_be[2]),
    .dmem_wdata(d_wdata[2]), .dmem_rdata(dmem_rdata),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0), .mem_stall(1'b0), .mem_req(),
    .retire_valid(rv[2]), .retire_pc(rpc[2]), .retire_instr(rin[2]),
    .retire_rd_we(rwe[2]), .retire_rd(rrd[2]), .retire_rd_val(rval[2]),
    .dbg_haltreq(rep_halt), .dbg_resumereq(rep_resume), .dbg_halted(halted[2]),
    .dbg_ar_valid(rep_valid), .dbg_ar_write(rep_valid), .dbg_ar_csr(rep_csr),
    .dbg_ar_regno(rep_regno), .dbg_ar_wdata(rep_wdata), .dbg_ar_rdata(ar_rdata[2]), .dbg_ar_done());

  // ---- outputs of each core as one vector ------------------------------------
  // A field counts only while it means something (address with a request, result
  // with a retirement): the unused values of a repaired core may differ.
  localparam int VW = 5*XLEN + XLEN + 4 + 5 + 4;
  logic [VW-1:0] o [0:2];
  for (genvar k = 0; k < 3; k++) begin : g_out
    wire req = d_re[k] | d_we[k];
    assign o[k] = { i_addr[k], d_re[k], d_we[k], rv[k], rv[k] & rwe[k],
                    d_addr[k]  & {XLEN{req}}, d_be[k] & {4{req}}, d_wdata[k] & {XLEN{d_we[k]}},
                    rpc[k] & {XLEN{rv[k]}}, rin[k] & {XLEN{rv[k]}},
                    rrd[k] & {5{rv[k] & rwe[k]}}, rval[k] & {XLEN{rv[k] & rwe[k]}} };
  end

  // ---- bitwise majority voters (mask any single faulty core, per bit) ------
  `define MAJ3(a,b,c) (((a)&(b)) | ((a)&(c)) | ((b)&(c)))
  wire [VW-1:0] v = `MAJ3(o[0], o[1], o[2]);
  wire [XLEN-1:0] rep_wdata = `MAJ3(ar_rdata[0], ar_rdata[1], ar_rdata[2]);
  wire [XLEN-1:0] v_i_addr, v_d_addr, v_d_wd, v_rpc, v_rin, v_rval;
  wire [3:0] v_d_be; wire [4:0] v_rrd; wire v_d_re, v_d_we, v_rv, v_rwe;
  assign {v_i_addr, v_d_re, v_d_we, v_rv, v_rwe, v_d_addr, v_d_be, v_d_wd, v_rpc, v_rin, v_rrd, v_rval} = v;

  // ---- agreement, fault reporting, repair ------------------------------------
  mist_esr_repair u_repair (
    .clk(clk), .rst(rst), .eq01(o[0] == o[1]), .eq02(o[0] == o[2]), .eq12(o[1] == o[2]), .halted(halted),
    .halt(rep_halt), .resume(rep_resume), .core_rst(rep_rst), .ar_valid(rep_valid), .ar_csr(rep_csr), .ar_regno(rep_regno),
    .fault_corrected(fault_corrected), .fault_core(fault_core), .uncorrectable(uncorrectable), .fault_unc(fault_unc),
    .repairing(repairing), .core_failed(core_failed));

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
