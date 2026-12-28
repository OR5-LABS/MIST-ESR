# Verification and test report: MIST-ESR

MIST-ESR combines two or three copies of the MIST-ES core (RV32IMAC with Zicsr, Zifencei and Zicntr, Machine mode).
All results below belong to RTL commit `780bcfc`. Simulator: Verilator 5.036.

An *upset* is one register bit that flips at a random time. A *reported double fault* is a case that the design cannot
correct and says so (`uncorrectable`, or a core given up).

## 1. Summary

The tests run on the TMR core: three cores, voter and repair (`rtl/mist_esr_tmr.sv`).

| Method | Without upsets | With random upsets |
| :--- | :--- | :--- |
| RISC-V architecture tests (`riscv-arch-test` `ff048d2`, Sail 0.17.1 reference) | **145 / 145** | 10 runs of all tests: 1,415 of 1,450 passed, 35 reported double faults, no unreported error |
| Random programs compared with Spike, memory always ready | 20,000,000 instructions, 0 differences | 19,771,132 instructions, 34,952 upsets, 9,868 repairs: 0 differences, 56 of 2,000 programs ended by a reported double fault |
| The same with random memory wait states | 20,000,000 instructions, 0 differences | 9,853,875 instructions, 23,635 upsets, 5,414 repairs: 0 differences, 41 of 1,000 programs ended by a reported double fault |
| Upset test: a program must run exactly as without upsets | – | 24,000 runs, 114,571 upsets, 51,488 repairs: no wrong result, 102 reported double faults |
| CoreMark and Dhrystone on the Arty A7-100T | validated, 110 MHz: 1.841 CoreMark/MHz, 0.751 DMIPS/MHz | – |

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
- report a double fault if there was one, in at most 2 % of the runs, and never give up a core.

| Periodic repair | Runs | Upsets | Repairs | Wrong results | Reported double faults |
| :--- | :---: | :---: | :---: | :---: | :---: |
| off | 12,000 | 56,330 | 15,645 | **0** | 56 |
| every 5,000 cycles | 12,000 | 58,241 | 35,843 | **0** | 46 |

No core was given up, and all programs with a reported double fault still had the right result.

Eight planted faults in the repair logic are all found by this test: no repair, no vote, and a missing `x0`, `mepc`,
`mcycleh`, `pc` or general register in the list of registers with 200 runs each; a state register that is not kept
three times is rarely hit and needed 3,000 runs.

### What the redundancy cannot do

Two upsets that are hidden in different cores at the same time can exceed the design. In the comparison with Spike,
97 of 3,000 programs ended with a reported double fault. In an earlier round, 1 program of 27.6 million compared
instructions with 54,251 upsets took a wrong branch without a report, and in a later one 3 of 2,000 programs had a wrong
value without a report: two cores had the same wrong bit, or made the same wrong decision, and outvoted the third. The rate of upsets in these tests is far above that of any real environment.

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

Digilent Arty A7-100T, Vivado 2023.2, benchmark SoC of `fpga/arty_bench` with the TMR core. Logs: `fpga/arty_bench/results`.

| | |
| :--- | :--- |
| Clock | 110 MHz, WNS +0.123 ns, WHS +0.043 ns after routing |
| CoreMark 1.0, 5,500 iterations, 27.1 s | 202.6 CoreMark, **1.841 CoreMark/MHz**, "Correct operation validated" |
| Dhrystone 2.1, 500,000 runs | 82.6 DMIPS, **0.751 DMIPS/MHz** |

The PC, which records when each UART line arrives, measured the same run time for CoreMark (27.15 s).

| Part | LUTs | Flip-flops | DSP | Block RAM |
| :--- | :---: | :---: | :---: | :---: |
| One core | 2,217 to 2,228 | 887 to 888 | 4 | – |
| Repair logic with the comparison | 611 | 856 | – | – |
| **TMR core (3 cores, voter, repair)** | **7,435** | **3,518** | **12** | – |
| Whole SoC | 7,499 | 3,680 | 12 | 72 |

The 72 block RAMs are three copies of 64 KB program and 32 KB data memory. No upsets were injected on the board.

## 7. Not covered

- The lockstep SoC has the same core, but only the tests of section 2.
- Upsets in the voter, the comparison logic between registers, the clock, the reset and the memories.
- The core with `SECURE=1`. It is part of the source, but the SoCs do not use it.
- No formal proof and no safety certification.
