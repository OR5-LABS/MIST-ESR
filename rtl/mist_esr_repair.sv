// ============================================================================
// mist_esr_repair.sv — compares the three TMR cores and brings an outvoted core
// back in step.
//
//   IDLE   the three cores run and are compared every cycle
//   HALT   a core disagreed: all three stop at their next instruction boundary.
//          A core that does not stop within 128 cycles, or was halted by the
//          upset itself, is reset and tried again.
//   COPY   every register is read from the three cores, voted and written back
//          to all of them, one every 6 cycles. mcycle stands still meanwhile.
//   RESUME all three continue together at the voted pc
//
// Program memory and data memory are not touched. A repair also corrects upsets
// that have not become visible yet, as long as no bit is wrong in two cores. If
// the three cores hold three different values of a register, that is reported.
// A core that needs a fourth repair without 1024 good cycles in between is
// marked in core_failed and stays outvoted; the other two are then compared.
// If all three disagree, that is reported as uncorrectable, and a repair is tried.
// A wrong bit in a register that is rarely used stays unnoticed, and a second one in another core could
// join it. So the same repair also runs every SCRUB cycles without a fault; nothing is reported then.
//
// The voter masks a fault at once. The comparison is pipelined for speed: a
// fault is reported, and its repair starts, two cycles later.
// The state and the copied value are kept three times and voted; every core has
// control signals from registers of its own. So an upset in here is masked, or
// reaches one core only, which is then repaired.
// Only for cores with SECURE=0: privilege level and PMP locks cannot be restored
// through the register port.
// ============================================================================
module mist_esr_repair #(
  parameter int VW    = 206,
  parameter int SCRUB = 1 << 20           // clock cycles between two repairs without a fault; 0 = none
)(
  input  logic            clk,
  input  logic            rst,
  input  logic [VW-1:0]   o0, o1, o2,       // outputs of the cores
  input  logic [2:0]      halted,
  // register port of core k = element k
  output logic [2:0]      halt,
  output logic [2:0]      resume,
  output logic [2:0]      core_rst,
  output logic [2:0]      ar_valid,
  output logic [2:0]      ar_write,
  output logic [2:0]      ar_csr,
  output logic [2:0][11:0] ar_regno,
  output logic [31:0]     ar_wdata,
  input  logic [2:0][31:0] ar_rdata,
  // reports
  output logic            fault_corrected,
  output logic [2:0]      fault_core,
  output logic            uncorrectable,
  output logic            fault_unc,
  output logic            repairing,
  output logic [2:0]      core_failed
);
  localparam logic [1:0] IDLE = 2'd0, HALT = 2'd1, COPY = 2'd2, RESUME = 2'd3;
  localparam logic [5:0] LAST = 6'd44;

  // ---- comparison: outputs registered, then equality registered -------------
  // {fetch, read, write, retire, rd written, byte enables, rd, fetch address, data address, store data, pc, instruction, result}
  (* dont_touch = "true" *) logic [VW-1:0] q0, q1, q2;
  function automatic logic [VW-1:0] used(input logic [VW-1:0] x);      // fields without meaning become 0
    logic ie, re, we, rv, rw; logic [3:0] be; logic [4:0] rd; logic [31:0] ia, da, wd, pc, in, val;
    {ie, re, we, rv, rw, be, rd, ia, da, wd, pc, in, val} = x;
    rw = rv & rw;
    used = {ie, re, we, rv, rw, be & {4{re|we}}, rd & {5{rw}}, ia & {32{ie}}, da & {32{re|we}}, wd & {32{we}},
            pc & {32{rv}}, in & {32{rv}}, val & {32{rw}}};
  endfunction
  logic eq01, eq02, eq12;
  always_ff @(posedge clk) begin
    q0 <= o0; q1 <= o1; q2 <= o2;
    if (rst) begin eq01 <= 1'b1; eq02 <= 1'b1; eq12 <= 1'b1; end
    else     begin eq01 <= (used(q0) == used(q1)); eq02 <= (used(q0) == used(q2)); eq12 <= (used(q1) == used(q2)); end
  end

  typedef struct packed {
    logic [1:0] st;
    logic [9:0] cnt;      // HALT: cycles; COPY: {register, phase}; IDLE: good cycles
    logic [2:0] bad;      // core under repair
    logic [1:0] strikes;  // repairs of this core without a good period in between
    logic [2:0] failed;
    logic       unc;
  } state_t;

  // ---- triplicated state, voted --------------------------------------------
  (* dont_touch = "true" *) state_t r0, r1, r2;
  state_t s, n;
  assign s = (r0 & r1) | (r0 & r2) | (r1 & r2);
  always_ff @(posedge clk)
    if (rst) begin r0 <= '0; r1 <= '0; r2 <= '0; end
    else     begin r0 <= n;  r1 <= n;  r2 <= n;  end

  wire [5:0] idx = s.cnt[8:3];
  wire [2:0] ph  = s.cnt[2:0];               // 0..5; 1: read, 4: write (seen by the cores one cycle later)
  (* dont_touch = "true" *) logic [31:0] a0, a1, a2, v0, v1, v2;       // as read; voted, three times

  // ---- time for a repair without a fault (an upset here only moves it) -------
  logic scrub_due;
  generate if (SCRUB != 0) begin : g_scrub
    logic [$clog2(SCRUB+1)-1:0] left;
    always_ff @(posedge clk) begin
      if (rst || s.st != IDLE) left <= $bits(left)'(SCRUB);
      else if (left != '0)     left <= left - 1'b1;
      scrub_due <= !rst && (s.st == IDLE) && (left == '0);
    end
  end else begin : g_noscrub
    assign scrub_due = 1'b0;
  end endgenerate

  // ---- who disagrees ---------------------------------------------------------
  wire [2:0] outlier = {!eq02 && !eq12, !eq01 && !eq12, !eq01 && !eq02};
  wire       all_eq  = eq01 && eq02 && eq12;
  wire       none_eq = !eq01 && !eq02 && !eq12;
  // The cores that are not under repair must agree with each other, until they have halted (the
  // comparison is two cycles late: the first cycle of COPY sees the last one before the halt).
  // Halted cores do nothing: a difference then is an upset in q0..q2.
  wire       until_halted = (s.st == HALT) || (s.st == COPY && s.cnt == '0);
  wire [2:0] out_of_use = s.failed | (until_halted ? s.bad : 3'b000);
  wire       good_differ = (out_of_use[0] && !eq12) || (out_of_use[1] && !eq02) || (out_of_use[2] && !eq01);

  assign repairing       = (s.st != IDLE);
  assign fault_corrected = !repairing && !all_eq && !none_eq && !good_differ;
  assign fault_core      = repairing ? 3'b000 : outlier;
  // Three different values of one register: two of them are wrong, so the vote cannot be trusted.
  wire       reg_differ  = (s.st == COPY) && (ph == 3'd3) && (a0 != a1) && (a0 != a2) && (a1 != a2);
  assign uncorrectable   = good_differ || (!repairing && none_eq) || reg_differ;
  assign fault_unc       = s.unc;
  assign core_failed     = s.failed;

  wire good_halted = &(halted | s.bad);
  wire timeout     = (s.st == HALT) && (&s.cnt[6:0]);
  // A core that is already halted when the request starts got there by the upset: it is not in debug
  // mode and would ignore the register writes.
  wire false_halt  = (s.st == HALT) && (s.cnt == '0) && |(halted & s.bad);

  // ---- register list: x0..x31, then the CSRs -------------------------------
  logic [11:0] regno;
  always_comb begin
    case (idx)
      6'd32:   regno = 12'h300;   // mstatus
      6'd33:   regno = 12'h304;   // mie
      6'd34:   regno = 12'h305;   // mtvec
      6'd35:   regno = 12'h340;   // mscratch
      6'd36:   regno = 12'h341;   // mepc
      6'd37:   regno = 12'h342;   // mcause
      6'd38:   regno = 12'h343;   // mtval
      6'd39:   regno = 12'hB00;   // mcycle, mcycleh, minstret, minstreth
      6'd40:   regno = 12'hB80;
      6'd41:   regno = 12'hB02;
      6'd42:   regno = 12'hB82;
      6'd43:   regno = 12'h7B0;   // dcsr
      6'd44:   regno = 12'h7B1;   // dpc: where the program continues
      default: regno = {7'd0, idx[4:0]};
    endcase
  end

  // ---- control signals, one set of registers for each core -------------------
  typedef struct packed { logic halt, resume, rst, valid, write, csr; logic [11:0] regno; } ctl_t;
  (* dont_touch = "true" *) ctl_t c0, c1, c2;
  ctl_t c;
  assign c.halt   = (s.st == HALT) || (s.st == COPY);
  assign c.resume = (s.st == RESUME);
  assign c.rst    = 1'b0;
  assign c.valid  = (s.st == COPY) && (ph == 3'd1 || ph == 3'd4);
  assign c.write  = (ph == 3'd4);
  assign c.csr    = idx[5];
  assign c.regno  = regno;
  wire [2:0] rst_now = (timeout || false_halt) ? s.bad : 3'b000;
  always_ff @(posedge clk)
    if (rst) begin c0 <= '0; c1 <= '0; c2 <= '0; end
    else begin c0 <= c; c1 <= c; c2 <= c; c0.rst <= rst_now[0]; c1.rst <= rst_now[1]; c2.rst <= rst_now[2]; end
  assign halt     = {c2.halt, c1.halt, c0.halt};
  assign resume   = {c2.resume, c1.resume, c0.resume};
  assign core_rst = {c2.rst, c1.rst, c0.rst};
  assign ar_valid = {c2.valid, c1.valid, c0.valid};
  assign ar_write = {c2.write, c1.write, c0.write};
  assign ar_csr   = {c2.csr, c1.csr, c0.csr};
  assign ar_regno = {c2.regno, c1.regno, c0.regno};

  // ---- voted register value ----------------------------------------------------
  wire [31:0] rmaj = (a0 & a1) | (a0 & a2) | (a1 & a2);
  always_ff @(posedge clk) begin
    if (ph == 3'd2) begin a0 <= ar_rdata[0]; a1 <= ar_rdata[1]; a2 <= ar_rdata[2]; end
    if (ph == 3'd3) begin v0 <= rmaj; v1 <= rmaj; v2 <= rmaj; end
  end
  assign ar_wdata = (v0 & v1) | (v0 & v2) | (v1 & v2);

  always_comb begin
    n = s;
    n.unc = s.unc | uncorrectable;
    case (s.st)
      IDLE: begin
        n.cnt = s.cnt + 10'd1;
        if (&s.cnt) n.strikes = 2'd0;
        // All three differ (two upsets at once): reported, and repaired bit by bit, which is right as long
        // as no bit is wrong in two cores. Nobody is reset then (bad = 0).
        if (none_eq && s.failed == 3'b000 && !(s.bad == 3'b000 && s.strikes == 2'd3)) begin
          n.strikes = (s.bad == 3'b000) ? s.strikes + 2'd1 : 2'd1;
          n.bad = 3'b000; n.cnt = '0; n.st = HALT;
        end else if (fault_corrected && (outlier & s.failed) == 3'b000) begin
          n.bad = outlier; n.cnt = '0;
          if (outlier == s.bad && s.strikes == 2'd3) n.failed = s.failed | outlier;
          else begin n.strikes = (outlier == s.bad) ? s.strikes + 2'd1 : 2'd1; n.st = HALT; end
        end else if (scrub_due && s.failed == 3'b000) begin
          n.bad = 3'b000; n.strikes = 2'd0; n.cnt = '0; n.st = HALT;
        end
      end
      HALT: begin
        n.cnt = s.cnt + 10'd1;
        if (&halted && !false_halt && !(|core_rst)) begin n.st = COPY; n.cnt = '0; end
        else if (timeout && s.bad == 3'b000) n.st = RESUME;       // a core does not stop: go on without a repair
        else if (timeout && good_halted) begin
          if (s.strikes == 2'd3) begin n.failed = s.failed | s.bad; n.st = COPY; n.cnt = '0; end
          else n.strikes = s.strikes + 2'd1;
        end
      end
      COPY: begin
        n.cnt = s.cnt + ((ph == 3'd5) ? 10'd3 : 10'd1);
        if (idx == LAST && ph == 3'd5) n.st = RESUME;
      end
      default: begin n.st = IDLE; n.cnt = '0; end
    endcase
  end
endmodule
