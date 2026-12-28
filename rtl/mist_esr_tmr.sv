// ============================================================================
// mist_esr_tmr.sv — three MIST-ES cores, majority voter and repair (TMR), with the
// memory and interrupt ports of one core. mist_esr_tmr_soc.sv adds memories.
//
// Where the dual-core lockstep SoC only *detects* divergence, TMR *corrects* it:
// three identical MIST-ES cores run the same stream, and a bitwise majority
// voter (a&b)|(a&c)|(b&c) on every core output produces the system output. A
// single faulty core is outvoted on every bit, so memory and retire stay
// correct and the program keeps running through the fault — the basis of
// high-integrity fault tolerance. The interrupt lines and mem_stall must be
// synchronous to clk: all cores have to see a change in the same cycle.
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
`include "mist_es_pkg.sv"

module mist_esr_tmr
  import mist_es_pkg::*;
#(
  parameter logic [XLEN-1:0] RESET_PC = 32'h0000_0000,
  parameter int              SCRUB    = 1 << 20    // cycles between repairs without a fault, 0 = none (mist_esr_repair.sv)
)(
  input  logic              clk,
  input  logic              rst,
  // synchronous memories, as for the core: a cycle with imem_en or dmem_re = 1 presents an address,
  // the data is used in the next cycle
  // Voted memory ports, timing as for one core. All writes belong here. With one instruction and one data
  // memory, connect these and give the read data to all three cores: imem_rdata = {3{...}}, dmem_rdata = {3{...}}.
  output logic [XLEN-1:0]   imem_addr,
  output logic              imem_en,
  output logic [XLEN-1:0]   dmem_addr,
  output logic              dmem_re,
  output logic              dmem_we,
  output logic [3:0]        dmem_be,
  output logic [XLEN-1:0]   dmem_wdata,
  // Read ports of core k = element k, before the voter, for a higher clock: every core reads copies of the
  // memories of its own. A wrong address then reaches one core only. Only for reads without side effects.
  output logic [2:0][XLEN-1:0] core_imem_addr,
  output logic [2:0]        core_imem_en,
  output logic [2:0][XLEN-1:0] core_dmem_addr,
  output logic [2:0]        core_dmem_re,
  input  logic [2:0][XLEN-1:0] imem_rdata,
  input  logic [2:0][XLEN-1:0] dmem_rdata,
  input  logic              irq_timer, irq_soft, irq_ext,
  input  logic              mem_stall,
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
  // per-core outputs
  logic [XLEN-1:0] i_addr [0:2];
  logic [XLEN-1:0] d_addr [0:2], d_wdata [0:2];
  logic            d_re [0:2], d_we [0:2];
  logic [3:0]      d_be [0:2];
  logic            i_en [0:2];
  logic            rv [0:2], rwe [0:2];
  logic [XLEN-1:0] rpc [0:2], rin [0:2], rval [0:2];
  logic [4:0]      rrd [0:2];
  logic            wwe [0:2];                      // register writes, one cycle after the retirement
  logic [4:0]      wrd [0:2];
  logic [XLEN-1:0] wval [0:2];

  // repair port (the debug port of the cores)
  logic [2:0]      rep_halt, rep_resume, rep_rst, rep_valid, rep_write, rep_csr, halted;
  logic [2:0][11:0] rep_regno;
  logic [2:0][31:0] ar_rdata;
  logic [31:0]     rep_wdata;

  // three explicit instances (explicit names keep fault-injection paths simple);
  // keep_hierarchy: synthesis must not merge the copies (check the size of each core in the utilization report)
  (* keep_hierarchy = "yes" *) mist_es_core #(.RESET_PC(RESET_PC)) u_core0 (
    .clk(clk), .rst(rst | rep_rst[0]), .imem_addr(i_addr[0]), .imem_en(i_en[0]), .imem_rdata(imem_rdata[0]),
    .dmem_addr(d_addr[0]), .dmem_re(d_re[0]), .dmem_we(d_we[0]), .dmem_be(d_be[0]),
    .dmem_wdata(d_wdata[0]), .dmem_rdata(dmem_rdata[0]),
    .irq_timer(irq_timer), .irq_soft(irq_soft), .irq_ext(irq_ext), .mem_stall(mem_stall),
    .retire_valid(rv[0]), .retire_pc(rpc[0]), .retire_instr(rin[0]),
    .retire_rd_we(rwe[0]), .retire_rd(rrd[0]), .retire_rd_val(rval[0]),
    .wr_we(wwe[0]), .wr_rd(wrd[0]), .wr_val(wval[0]),
    .dbg_haltreq(rep_halt[0]), .dbg_resumereq(rep_resume[0]), .dbg_halted(halted[0]),
    .dbg_ar_valid(rep_valid[0]), .dbg_ar_write(rep_write[0]), .dbg_ar_csr(rep_csr[0]),
    .dbg_ar_regno(rep_regno[0]), .dbg_ar_wdata(rep_wdata), .dbg_ar_rdata(ar_rdata[0]), .dbg_ar_done());
  (* keep_hierarchy = "yes" *) mist_es_core #(.RESET_PC(RESET_PC)) u_core1 (
    .clk(clk), .rst(rst | rep_rst[1]), .imem_addr(i_addr[1]), .imem_en(i_en[1]), .imem_rdata(imem_rdata[1]),
    .dmem_addr(d_addr[1]), .dmem_re(d_re[1]), .dmem_we(d_we[1]), .dmem_be(d_be[1]),
    .dmem_wdata(d_wdata[1]), .dmem_rdata(dmem_rdata[1]),
    .irq_timer(irq_timer), .irq_soft(irq_soft), .irq_ext(irq_ext), .mem_stall(mem_stall),
    .retire_valid(rv[1]), .retire_pc(rpc[1]), .retire_instr(rin[1]),
    .retire_rd_we(rwe[1]), .retire_rd(rrd[1]), .retire_rd_val(rval[1]),
    .wr_we(wwe[1]), .wr_rd(wrd[1]), .wr_val(wval[1]),
    .dbg_haltreq(rep_halt[1]), .dbg_resumereq(rep_resume[1]), .dbg_halted(halted[1]),
    .dbg_ar_valid(rep_valid[1]), .dbg_ar_write(rep_write[1]), .dbg_ar_csr(rep_csr[1]),
    .dbg_ar_regno(rep_regno[1]), .dbg_ar_wdata(rep_wdata), .dbg_ar_rdata(ar_rdata[1]), .dbg_ar_done());
  (* keep_hierarchy = "yes" *) mist_es_core #(.RESET_PC(RESET_PC)) u_core2 (
    .clk(clk), .rst(rst | rep_rst[2]), .imem_addr(i_addr[2]), .imem_en(i_en[2]), .imem_rdata(imem_rdata[2]),
    .dmem_addr(d_addr[2]), .dmem_re(d_re[2]), .dmem_we(d_we[2]), .dmem_be(d_be[2]),
    .dmem_wdata(d_wdata[2]), .dmem_rdata(dmem_rdata[2]),
    .irq_timer(irq_timer), .irq_soft(irq_soft), .irq_ext(irq_ext), .mem_stall(mem_stall),
    .retire_valid(rv[2]), .retire_pc(rpc[2]), .retire_instr(rin[2]),
    .retire_rd_we(rwe[2]), .retire_rd(rrd[2]), .retire_rd_val(rval[2]),
    .wr_we(wwe[2]), .wr_rd(wrd[2]), .wr_val(wval[2]),
    .dbg_haltreq(rep_halt[2]), .dbg_resumereq(rep_resume[2]), .dbg_halted(halted[2]),
    .dbg_ar_valid(rep_valid[2]), .dbg_ar_write(rep_write[2]), .dbg_ar_csr(rep_csr[2]),
    .dbg_ar_regno(rep_regno[2]), .dbg_ar_wdata(rep_wdata), .dbg_ar_rdata(ar_rdata[2]), .dbg_ar_done());


  // ---- outputs of each core as one vector ------------------------------------
  // The comparison (mist_esr_repair.sv) ignores fields that mean nothing in a cycle, such as an address
  // without a request: these values of a repaired core may differ.
  // The fetch address is the slowest signal of the core and is left out: a wrong one shows as a wrong pc or
  // instruction at the next retirement.
  localparam int VW = 5*XLEN + 5 + 4 + 5;
  wire [VW-1:0] o [0:2];
  for (genvar k = 0; k < 3; k++) begin : g_out
    // the result is compared where it is written, from registers: the result path itself has no time for it
    assign o[k] = { i_en[k], d_re[k], d_we[k], rv[k], wwe[k], d_be[k], wrd[k],
                    d_addr[k], d_wdata[k], rpc[k], rin[k], wval[k] };
    assign core_imem_addr[k] = i_addr[k];
    assign core_imem_en[k]   = i_en[k];
    assign core_dmem_addr[k] = d_addr[k];
    assign core_dmem_re[k]   = d_re[k];
  end

  // ---- bitwise majority voters (mask any single faulty core, per bit) ------
  `define MAJ3(a,b,c) (((a)&(b)) | ((a)&(c)) | ((b)&(c)))
  wire [XLEN-1:0] v_i_addr, v_d_addr, v_d_wd, v_rpc, v_rin, v_rval;
  wire [3:0] v_d_be; wire [4:0] v_rrd; wire v_i_en, v_d_re, v_d_we, v_rv, v_rwe;
  assign v_i_addr = `MAJ3(i_addr[0], i_addr[1], i_addr[2]);
  assign v_i_en   = `MAJ3(i_en[0], i_en[1], i_en[2]);
  assign v_d_addr = `MAJ3(d_addr[0], d_addr[1], d_addr[2]);
  assign v_d_re   = `MAJ3(d_re[0], d_re[1], d_re[2]);
  assign v_d_we   = `MAJ3(d_we[0], d_we[1], d_we[2]);
  assign v_d_be   = `MAJ3(d_be[0], d_be[1], d_be[2]);
  assign v_d_wd   = `MAJ3(d_wdata[0], d_wdata[1], d_wdata[2]);
  assign v_rv     = `MAJ3(rv[0], rv[1], rv[2]);
  assign v_rwe    = `MAJ3(rwe[0], rwe[1], rwe[2]);
  assign v_rrd    = `MAJ3(rrd[0], rrd[1], rrd[2]);
  assign v_rpc    = `MAJ3(rpc[0], rpc[1], rpc[2]);
  assign v_rin    = `MAJ3(rin[0], rin[1], rin[2]);
  assign v_rval   = `MAJ3(rval[0], rval[1], rval[2]);

  // ---- comparison, fault reporting, repair ------------------------------------
  mist_esr_repair #(.VW(VW), .SCRUB(SCRUB)) u_repair (
    .clk(clk), .rst(rst), .o0(o[0]), .o1(o[1]), .o2(o[2]), .halted(halted),
    .halt(rep_halt), .resume(rep_resume), .core_rst(rep_rst), .ar_valid(rep_valid), .ar_write(rep_write),
    .ar_csr(rep_csr), .ar_regno(rep_regno), .ar_wdata(rep_wdata), .ar_rdata(ar_rdata),
    .fault_corrected(fault_corrected), .fault_core(fault_core), .uncorrectable(uncorrectable), .fault_unc(fault_unc),
    .repairing(repairing), .core_failed(core_failed));

  // ---- voted retire = outputs of the system --------------------------------------
  assign imem_addr = v_i_addr; assign imem_en = v_i_en;
  assign dmem_addr = v_d_addr; assign dmem_re = v_d_re; assign dmem_we = v_d_we;
  assign dmem_be = v_d_be; assign dmem_wdata = v_d_wd;
  assign retire_valid=v_rv; assign retire_pc=v_rpc; assign retire_instr=v_rin;
  assign retire_rd_we=v_rwe; assign retire_rd=v_rrd; assign retire_rd_val=v_rval;
  `undef MAJ3
endmodule
