// Upset test of the TMR SoC: single register bits flip at random times in random cores (or in the repair
// controller). Reference = the same program without upsets. Checked: the voted retirements (pc, instruction,
// result) and the tohost value are the same; a repair leaves every restored register equal in the three cores.
// Two upsets that are hidden at the same time can exceed the design: such a run must be reported
// (uncorrectable), and at most 2 % of the runs may end like this. No core may be given up.
// seu <hex> <first seed> <runs> <minimum gap> <maximum gap> [quiet cycles at the end]
#include "Vmist_esr_tmr_soc.h"
#include "Vmist_esr_tmr_soc___024root.h"
#include "verilated.h"
#include "targets.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <map>
#include <random>
#include <string>
#include <vector>
typedef uint32_t u32;
struct Ret { u32 pc, in, rd, val; bool operator==(const Ret &o) const { return pc == o.pc && in == o.in && rd == o.rd && val == o.val; } };
static std::vector<u32> prog; static const int NT = sizeof(targets) / sizeof(targets[0]);
struct Run { std::vector<Ret> r; u32 tohost = 0; bool done = false, unc = false; int failed = 0, cycles = 0, upsets = 0, repairs = 0, badcopy = 0, unequal = 0; std::string last, diff; };
// registers that differ between the cores; restored = only those that a repair writes
static std::string unequal(R &r, bool restored) {
  static const char *const L[] = {"__DOT__regs", "__DOT__mstatus", "__DOT__mie", "__DOT__xr", "__DOT__mcycle", "__DOT__minstret", "__DOT__dpc", "__DOT__dcsr_ebreakm", "__DOT__dcsr_step"};
  static std::vector<std::pair<const Target *, const Target *>> all, some;
  if (all.empty()) { std::map<std::string, const Target *> m; for (auto &x : targets) if (x.who == 0) m[std::string(x.name).substr(7)] = &x;
    for (auto &x : targets) if (x.who == 1 || x.who == 2) { const Target *y = m.at(std::string(x.name).substr(7)); all.push_back({&x, y}); for (auto l : L) { std::string n = x.name, e = l; if (n.size() > e.size() && n.compare(n.size() - e.size(), e.size(), e) == 0) some.push_back({&x, y}); } }
    if (some.size() != 2 * sizeof(L) / sizeof(L[0])) { printf("FAIL register list: %zu\n", some.size()); exit(1); } }
  std::string w; for (auto &q : restored ? some : all) { bool xr = strstr(q.first->name, "__DOT__xr") != nullptr; for (int b = 0; b < q.first->bits; b++) if (!(xr && (b / 32 == 4 || b / 32 > 5)) && q.first->get(r, b) != q.second->get(r, b)) { if (w.size() < 200) w += std::string(q.first->name) + "[" + std::to_string(b) + "] "; break; } }
  return w; }
static Run run(uint64_t seed, int gmin, int gmax, int tail, const std::vector<Ret> *ref) {
  VerilatedContext c; Vmist_esr_tmr_soc t{&c}; R &r = *t.rootp; std::mt19937_64 g(seed); Run o;
  for (int i = 0; i < 8192; i++) { r.mist_esr_tmr_soc__DOT__imem[i] = i < (int)prog.size() ? prog[i] : 0x13; r.mist_esr_tmr_soc__DOT__dram[i] = 0; }
  static std::vector<int> bycore[4]; if (bycore[0].empty()) for (int i = 0; i < NT; i++) for (int b = 0; b < targets[i].bits; b++) bycore[targets[i].who].push_back(i << 12 | b);
  t.rst = 1; for (int i = 0; i < 4; i++) { t.clk = 0; t.eval(); t.clk = 1; t.eval(); } t.clk = 0; t.rst = 0; t.eval();
  int next = gmax ? 5 + g() % gmax : -1; bool rep = false; int end = -1, rep_start = 0, last_upset = -1;
  for (int cyc = 0; cyc < 400000; cyc++) {
    if (cyc == next && end < 0) { int who = g() % 16 == 0 ? 3 : g() % 3;
      // half of the upsets anywhere, the other half outside the register file, which holds most of the bits
      int x; do x = bycore[who][g() % bycore[who].size()]; while (who < 3 && (g() & 1) && targets[x >> 12].bits > 900);
      targets[x >> 12].flip(r, x & 4095); o.upsets++; last_upset = cyc; o.last = std::string(targets[x >> 12].name) + "[" + std::to_string(x & 4095) + "] cycle " + std::to_string(cyc); next = cyc + gmin + g() % (gmax - gmin + 1); t.eval(); }
    if (t.retire_valid && end < 0) { Ret q; q = Ret{t.retire_pc, t.retire_instr, t.retire_rd_we ? t.retire_rd : 0u, t.retire_rd_we ? t.retire_rd_val : 0u};
      if (ref && (o.r.size() >= ref->size() || !((*ref)[o.r.size()] == q))) { o.diff = "retirement " + std::to_string(o.r.size()) + " differs, cycle " + std::to_string(cyc) + ", last upset " + o.last; o.cycles = cyc; o.unc = t.fault_unc; o.failed = t.core_failed; return o; }
      o.r.push_back(q); }
    if (t.repairing && !rep) { o.repairs++; rep_start = cyc; }
    // right after a repair every restored register must be equal in the three cores (unless an upset fell into the repair)
    if (!t.repairing && rep && last_upset < rep_start) { std::string w = unequal(r, true); if (!w.empty()) { o.badcopy++; o.diff = "after repair: " + w; } }
    rep = t.repairing;
    t.clk = 1; t.eval(); t.clk = 0; t.eval();
    if (t.tohost_we && end < 0) { o.tohost = t.tohost; o.done = true; o.cycles = cyc; end = cyc + tail; }
    if (cyc == end) break; }
  o.unc = t.fault_unc; o.failed = t.core_failed;
  { std::string w = unequal(r, false); o.unequal = !w.empty(); if (o.diff.empty()) o.diff = w; }
  return o; }
int main(int, char **a) {
  std::ifstream f(a[1]); std::string l; while (f >> l) prog.push_back(strtoul(l.c_str(), 0, 16));
  uint64_t s0 = atoll(a[2]); int n = atoi(a[3]), g0 = atoi(a[4]), g1 = atoi(a[5]), tail = a[6] ? atoi(a[6]) : 0;
  Run ref = run(0, 0, 0, tail, nullptr); if (!ref.done || ref.unc || (ref.repairs != 0) != (SCRUB != 0) || ref.unequal) { printf("FAIL reference run: done=%d repairs=%d unequal=%d %s\n", ref.done, ref.repairs, ref.unequal, ref.diff.c_str()); return 1; }
  long up = 0, rep = 0, ret = 0; int silent = 0, bad = 0, uneq = 0, lost = 0, unc = 0, giveup = 0; int worst = 0; std::map<std::string, int> left;
  for (int i = 0; i < n; i++) { Run o = run(s0 + i, g0, g1, tail, &ref.r); up += o.upsets; rep += o.repairs; ret += o.badcopy; if (o.cycles > worst) worst = o.cycles;
    bool wrong = !o.done || o.tohost != ref.tohost || o.r.size() != ref.r.size(); lost += wrong; silent += wrong && !o.unc && !o.failed; unc += o.unc; giveup += o.failed != 0; uneq += o.unequal != 0;
    if (wrong || o.unc || o.failed || o.badcopy) { if (bad++ < 5) printf("  seed %llu: done=%d uncorrectable=%d core_failed=%d upsets=%d repairs=%d %s (last %s)\n", (unsigned long long)(s0 + i), o.done, o.unc, o.failed, o.upsets, o.repairs, o.diff.c_str(), o.last.c_str()); }
    else if (o.unequal) { std::string k; for (char ch : o.diff.substr(0, o.diff.find('['))) k += ch; left[k.substr(k.find("__DOT__") + 7)]++; } }
  printf("reference %zu instructions, %d cycles; %d runs, %ld upsets, %ld repairs (%ld left a register unequal), longest run %d cycles\n", ref.r.size(), ref.cycles, n, up, rep, ret, worst);
  printf("wrong or unfinished %d (%d of them not reported), uncorrectable %d, core given up %d, registers still unequal at the end %d\n", lost, silent, unc, giveup, uneq);
  for (auto &k : left) printf("   left over: %s %d\n", k.first.c_str(), k.second);
  // Two hidden upsets at once exceed the design: they have to be reported, and to be rare.
  // At this rate of upsets a core is never given up.
  bool fail = silent || ret || giveup || lost > unc || unc > (n >= 100 ? n / 50 : 2);
  puts(fail ? "UPSET TEST FAIL" : "UPSET TEST PASS"); return fail; }
