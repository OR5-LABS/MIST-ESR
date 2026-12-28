// ============================================================================
// mist_esr_repair.sv — brings an outvoted core of the TMR SoC back in step.
//
//   IDLE   the three cores run and are compared every cycle
//   HALT   a core disagreed: all three stop at their next instruction boundary.
//          A core that does not stop within 128 cycles, or was halted by the
//          upset itself, is reset and tried again.
//   COPY   every register is read from the three cores, voted (in the SoC) and
//          written back to all of them in the same cycle, one every 2 cycles
//   RESUME all three continue together at the voted pc
//
// Program memory and data memory are not touched. A repair also corrects upsets
// that have not become visible yet, as long as no bit is wrong in two cores.
// A core that needs a fourth repair without 1024 good cycles in between is
// marked in core_failed and stays outvoted; the other two are then compared.
//
// All state is kept three times and voted, so an upset in here is masked too.
// Only for cores with SECURE=0: privilege level, PMP locks and the shadow stack
// cannot be restored through the register port.
// ============================================================================
module mist_esr_repair (
  input  logic        clk,
  input  logic        rst,
  input  logic        eq01, eq02, eq12,     // outputs of two cores are equal
  input  logic [2:0]  halted,
  // to the cores
  output logic        halt,
  output logic        resume,
  output logic [2:0]  core_rst,
  output logic        ar_valid,             // write the voted register back
  output logic        ar_csr,
  output logic [11:0] ar_regno,
  // reports
  output logic        fault_corrected,
  output logic [2:0]  fault_core,
  output logic        uncorrectable,
  output logic        fault_unc,
  output logic        repairing,
  output logic [2:0]  core_failed
);
  localparam logic [1:0] IDLE = 2'd0, HALT = 2'd1, COPY = 2'd2, RESUME = 2'd3;
  localparam logic [5:0] LAST = 6'd44;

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

  // ---- who disagrees ---------------------------------------------------------
  wire [2:0] outlier = {!eq02 && !eq12, !eq01 && !eq12, !eq01 && !eq02};
  wire       all_eq  = eq01 && eq02 && eq12;
  wire       none_eq = !eq01 && !eq02 && !eq12;
  // The cores that are not under repair must agree with each other.
  wire [2:0] out_of_use = s.failed | ((s.st != IDLE) ? s.bad : 3'b000);
  wire       good_differ = (out_of_use[0] && !eq12) || (out_of_use[1] && !eq02) || (out_of_use[2] && !eq01);

  assign repairing       = (s.st != IDLE);
  assign fault_corrected = !rst && !repairing && !all_eq && !none_eq && !good_differ;
  assign fault_core      = (rst || repairing) ? 3'b000 : outlier;
  assign uncorrectable   = !rst && (good_differ || (!repairing && none_eq));
  assign fault_unc       = s.unc;
  assign core_failed     = s.failed;

  wire       good_halted = &(halted | s.bad);
  wire       timeout     = (s.st == HALT) && (&s.cnt[6:0]);
  assign halt     = (s.st == HALT) || (s.st == COPY);
  assign resume   = (s.st == RESUME);
  // A core that is already halted when the request starts got there by the upset: it is not in debug
  // mode and would ignore the register writes.
  wire       false_halt  = (s.st == HALT) && (s.cnt == '0) && |(halted & s.bad);
  assign core_rst = (timeout || false_halt) ? s.bad : 3'b000;
  assign ar_valid = (s.st == COPY) && !s.cnt[0];

  // ---- register list: x1..x31, then the CSRs -------------------------------
  wire [5:0] idx = s.cnt[6:1];
  assign ar_csr = idx[5];
  always_comb begin
    case (idx)
      6'd32:   ar_regno = 12'h300;   // mstatus
      6'd33:   ar_regno = 12'h304;   // mie
      6'd34:   ar_regno = 12'h305;   // mtvec
      6'd35:   ar_regno = 12'h340;   // mscratch
      6'd36:   ar_regno = 12'h341;   // mepc
      6'd37:   ar_regno = 12'h342;   // mcause
      6'd38:   ar_regno = 12'h343;   // mtval
      6'd39:   ar_regno = 12'hB00;   // mcycle, mcycleh, minstret, minstreth
      6'd40:   ar_regno = 12'hB80;
      6'd41:   ar_regno = 12'hB02;
      6'd42:   ar_regno = 12'hB82;
      6'd43:   ar_regno = 12'h7B0;   // dcsr
      6'd44:   ar_regno = 12'h7B1;   // dpc: where the program continues
      default: ar_regno = {7'd0, idx[4:0]};
    endcase
  end

  always_comb begin
    n = s;
    n.unc = s.unc | uncorrectable;
    case (s.st)
      IDLE: begin
        n.cnt = s.cnt + 10'd1;
        if (&s.cnt) n.strikes = 2'd0;
        if (fault_corrected && (outlier & s.failed) == 3'b000) begin
          n.bad = outlier; n.cnt = '0;
          if (outlier == s.bad && s.strikes == 2'd3) n.failed = s.failed | outlier;
          else begin n.strikes = (outlier == s.bad) ? s.strikes + 2'd1 : 2'd1; n.st = HALT; end
        end
      end
      HALT: begin
        n.cnt = s.cnt + 10'd1;
        if (&halted) begin n.st = COPY; n.cnt = '0; end
        else if (timeout && good_halted) begin
          if (s.strikes == 2'd3) begin n.failed = s.failed | s.bad; n.st = COPY; n.cnt = '0; end
          else n.strikes = s.strikes + 2'd1;
        end
      end
      COPY: begin
        n.cnt = s.cnt + 10'd1;
        if (idx == LAST && s.cnt[0]) n.st = RESUME;
      end
      default: begin n.st = IDLE; n.cnt = '0; end
    endcase
  end
endmodule
