# Verification and test report: MIST-ESR

MIST-ESR combines two or three copies of the MIST-ES core (RV32IMAC with Zicsr, Zifencei and Zicntr, Machine mode).
All results below belong to RTL commit `@@COMMIT@@`. Simulator: Verilator 5.036.

An *upset* is one register bit that flips at a random time. A *reported double fault* is a case that the design cannot
correct and says so (`uncorrectable`, or a core given up).

## 1. Summary

The tests run on the TMR core: three cores, voter and repair (`rtl/mist_esr_tmr.sv`).

| Method | Without upsets | With random upsets |
| :--- | :--- | :--- |
| RISC-V architecture tests (`riscv-arch-test` `ff048d2`, Sail 0.17.1 reference) | @@ARCH@@ | @@ARCHSEU@@ |
| Random programs compared with Spike, memory always ready | @@SPIKE0@@ | @@SPIKE0SEU@@ |
| The same with random memory wait states | @@SPIKE1@@ | @@SPIKE1SEU@@ |
| Upset test: a program must run exactly as without upsets | – | @@SEU@@ |
| CoreMark and Dhrystone on the Arty A7-100T | @@BOARD@@ | – |

## 2. Repository regression

`./run_tests.sh` compares the exit code and the number of PASS and FAIL lines of every script with
`tests/expected.txt`.

| Script | What it checks | PASS lines |
| :--- | :--- | :---: |
| `build.sh` | Lockstep: a clean run, and detection of a forced fault. TMR: a clean run without any report, and the right result with a permanent fault in one core | 4 |
| `run_debug.sh` | JTAG debugging of the core: halt, resume, register, CSR and memory access, single step; negative control | 2 |
| `run_rvfi.sh` | Consistency of the retirement trace; both lockstep cores retire the same stream; negative control | 2 |
| `run_seu.sh` | Random upsets in the TMR cores and the repair logic, without and with the periodic repair | 4 |

## 3. Upset test

`run_seu.sh` flips single bits in every register of the three cores (register file, CSRs, state machine, pipeline and
multiplier registers) and of the repair logic, one every 1,500 to 4,000 clock cycles. The program uses all registers,
loads and stores of every size, multiply, divide, atomics, LR/SC, compressed code and traps. Every run must

- retire the same instructions with the same results as without upsets;
- leave every restored register equal in the three cores after each repair;
- report a double fault if there was one, in at most 2 % of the runs.

@@SEUTABLE@@

Eight planted faults in the repair logic are all found by this test: no repair, no vote, a state register that is not
kept three times, and a missing `x0`, `mepc`, `mcycleh`, `pc` or general register in the list of registers.

### What the redundancy cannot do

Two upsets that are hidden in different cores at the same time can exceed the design. In the comparison with Spike,
@@DOUBLE@@ programs ended with a reported double fault. In an earlier round, 1 program of 27.6 million compared
instructions with 54,251 upsets took a wrong branch without a report: two faulty cores made the same wrong decision and
outvoted the third. The rate of upsets in these tests is far above that of any real environment.

## 4. RISC-V architecture tests

Every test compares its results with values computed by the Sail RISC-V model. They ran on the voted outputs.

| Group | Passed |
| :--- | :---: |
| I | 39 / 39 |
| M, Zmmul | 12 / 12 |
| Zaamo, Zalrsc | 11 / 11 |
| Zca | 26 / 26 |
| Zicsr, Zicntr, Zifencei | 9 / 9 |
| Exceptions | 7 / 7 |
| Interrupts | 12 / 12 |
| Machine-mode CSRs and trap return (Sm) | 29 / 29 |
| **Total** | **145 / 145** |

## 5. Comparison with Spike

Random programs with interrupts run on the TMR core and on Spike (`7d673bd`). After every instruction the pc, the
encoding, the result, the memory writes and the trap state are compared. Without wait states every core reads through
its own port; with wait states one memory is connected to the voted ports. Upsets go into two of the three cores and
into the repair logic, because the trap state is read from the first core.

## 6. FPGA

@@FPGA@@

## 7. Not covered

- The lockstep SoC has the same core, but only the tests of section 2.
- Upsets in the voter, the comparison logic between registers, the clock, the reset and the memories.
- The core with `SECURE=1`. It is part of the source, but the SoCs do not use it.
- No formal proof and no safety certification.
