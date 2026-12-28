// The TMR core with synchronous memories. The outputs are registered: they describe the
// instruction that finished in the previous cycle, and the state before it.
// The trap state is read from core 0: upsets go into the other two cores only.
`define C u_tmr.u_core0
module dut #(parameter bit STALL = 0, parameter int SCRUB = 0) (
  input wire clk, rst, input wire [2:0] irq,      // external, software, timer
  output logic rv, output logic [31:0] rpc, rin, output logic rwe, output logic [4:0] rrd, output logic [31:0] rval,
  output logic rtrap, rirq, output logic [2:0] rmip, rimip, rhigh,   // it trapped; an interrupt was taken before it; lines: seen by it, at the interrupt, high all the time
  output logic wv, output logic [31:0] wa, wd, output logic [3:0] wb,
  output logic [1:0] c_prv, output logic [31:0] c_mstatus, c_mie, c_mtvec, c_mscratch, c_mepc, c_mcause, c_mtval,
  output logic [2:0] c_mseccfg, output logic [63:0] c_pmpcfg, output logic [31:0] c_pmpaddr [0:7],
  output wire scrub_on, output wire fault_unc, repairing, output wire [2:0] core_failed);
  // Memory without wait states: every core reads through its own port. With wait states: one memory on the
  // voted ports. Writes are always voted.
  wire [2:0][31:0] cia, cra; wire [2:0] cien, cre; wire [31:0] via; wire vien, vre;
  assign ia = STALL ? {3{via}} : cia; assign ien = STALL ? {3{vien}} : cien; assign ra = STALL ? {3{da}} : cra; assign re = STALL ? {3{vre}} : cre;
  wire [2:0][31:0] ia, ra; wire [2:0] ien, re; wire [31:0] da, dw; wire dwe; wire [3:0] dbe; wire cv, cwe; wire [31:0] cpc, cin, cval; wire [4:0] crd;
  logic [31:0] mem [0:65535] /*verilator public_flat_rw*/;
  // STALL=1: every access waits a random number of cycles (none in half of the cases). Read data is there for one
  // cycle, in all others there is garbage. An access while the memory is busy is a protocol error and is not done.
  logic [31:0] lfsr; logic [2:0][31:0] ir, iq, dr, dq; logic [2:0] ip, dp; logic busy; wire stall = busy;
  always_ff @(posedge clk) lfsr <= rst ? 32'h1 : {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
  wire wait_more = STALL && lfsr[0];
  always_ff @(posedge clk) begin
    ir <= {3{32'hDEAD_BEEF}}; dr <= {3{32'hDEAD_BEEF}};
    if (rst) begin busy <= 1'b0; ip <= '0; dp <= '0; end
    else if (busy) begin
      if ((|ien) || (|re) || dwe) begin $display("ACCESS WHILE THE MEMORY IS BUSY"); $stop; end
      if (!wait_more) begin busy <= 1'b0; for (int k = 0; k < 3; k++) if (ip[k]) ir[k] <= iq[k]; for (int k = 0; k < 3; k++) if (dp[k]) dr[k] <= dq[k]; end
    end else if ((|ien) || (|re) || dwe) begin
      ip <= ien; dp <= re; for (int k = 0; k < 3; k++) iq[k] <= mem[ia[k][17:2]]; for (int k = 0; k < 3; k++) dq[k] <= mem[ra[k][17:2]];
      if (wait_more) busy <= 1'b1;
      else begin for (int k = 0; k < 3; k++) if (ien[k]) ir[k] <= mem[ia[k][17:2]]; for (int k = 0; k < 3; k++) if (re[k]) dr[k] <= mem[ra[k][17:2]]; end
    end
  end
  wire trap = `C.trap, ev = !rst && cv;
  logic pend; logic [2:0] pmip, high;
  always_ff @(posedge clk) begin
    if (dwe && !rst) for (int i = 0; i < 4; i++) if (dbe[i]) mem[da[17:2]][8*i +: 8] <= dw[8*i +: 8];
    wv <= dwe && !rst; wa <= da; wd <= dw; wb <= dbe; rv <= ev; high <= ev ? '1 : high & irq;
    if (ev) begin
      rpc <= cpc; rin <= cin; rwe <= cwe; rrd <= crd; rval <= cval; rtrap <= trap; rmip <= irq; rimip <= pmip; rirq <= pend; rhigh <= high & irq; pend <= 1'b0;
      c_prv <= `C.u_csr.priv; c_mie <= `C.u_csr.mie; c_mtvec <= `C.u_csr.mtvec; c_mscratch <= `C.u_csr.mscratch; c_mepc <= `C.u_csr.mepc; c_mcause <= `C.u_csr.mcause; c_mtval <= `C.u_csr.mtval;
      c_mstatus <= {`C.u_csr.mstatus[31:13], 2'b11, `C.u_csr.mstatus[10:0]};   // as software reads it
      c_mseccfg <= `C.u_csr.mseccfg; c_pmpcfg <= `C.u_csr.pmpcfg_r[63:0]; for (int i = 0; i < 8; i++) c_pmpaddr[i] <= `C.u_csr.pmpaddr_r[32*i +: 32];
    end
    if (`C.take_irq) begin pend <= 1'b1; pmip <= irq; end
    if (rst) begin pend <= 1'b0; rirq <= 1'b0; high <= '0; end
  end
  assign scrub_on = SCRUB != 0;
  mist_esr_tmr #(.SCRUB(SCRUB)) u_tmr (.clk, .rst, .imem_addr(via), .imem_en(vien), .core_imem_addr(cia), .core_imem_en(cien), .core_dmem_addr(cra), .core_dmem_re(cre), .imem_rdata(ir), .mem_stall(stall),
    .dmem_addr(da), .dmem_re(vre), .dmem_we(dwe), .dmem_be(dbe), .dmem_wdata(dw), .dmem_rdata(dr), .irq_timer(irq[0]), .irq_soft(irq[1]), .irq_ext(irq[2]),
    .fault_corrected(), .fault_core(), .uncorrectable(), .fault_unc, .repairing, .core_failed,
    .retire_valid(cv), .retire_pc(cpc), .retire_instr(cin), .retire_rd_we(cwe), .retire_rd(crd), .retire_rd_val(cval));
endmodule
