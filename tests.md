# MIST-ESR test report

All results belong to RTL commit `780bcfc`; later commits change tests, documents and comments.

An *upset* is one register bit that flips at a random time. A *reported double fault* is a case of two wrong cores that the design
reports (`uncorrectable`, or a core given up).

## 1. Summary

| Test | What it checks | Amount | Result | Section |
| :--- | :--- | :--- | :--- | :---: |
| Repository regression | Lockstep, TMR, debug, trace, upsets | 4 scripts | 4 / 4 | 2 |
| RISC-V architecture tests | ISA, traps, interrupts, CSRs | 145 tests | **145 / 145** | 4 |
| Architecture tests with upsets | The same while registers are hit | 1,450 test runs | 1,415 passed, 35 reported double faults | 4 |
| Random programs against Spike | Every instruction, trap and interrupt | 40,000,000 instructions | 0 differences | 5 |
| Random programs against Spike with upsets | The same while registers are hit | 29,625,007 instructions, 58,587 upsets | 0 differences | 5 |
| Upset test | Result and state after each repair | 24,000 runs, 114,571 upsets | 0 wrong results | 6 |
| Check of all instruction codes | Legal codes run, others trap | Every 16-bit and 32-bit code | no difference | 7 |
| Planted faults | Quality of the upset test | 8 faults | 8 found | 8 |
| CoreMark and Dhrystone | Speed on the board, 110 MHz | 27.1 s and 3.4 s | 1.842 CoreMark/MHz, 0.752 DMIPS/MHz | 9 |

Tools: Verilator 5.036, Spike `7d673bd`, `riscv-arch-test` `ff048d2` with the Sail RISC-V model 0.17.1, GCC 14.2.0 (architecture tests: GCC 15), Vivado 2023.2.
Unless a section says otherwise, the tests run on the TMR core `rtl/mist_esr_tmr.sv`: three cores, voter and repair.

## 2. Repository regression

`./run_tests.sh` compares the exit code and the number of PASS and FAIL lines of every script with `tests/expected.txt`.

| Script | Design | What it checks | PASS lines | Result |
| :--- | :--- | :--- | :---: | :---: |
| `build.sh` | Lockstep and TMR SoC | Four runs of the smoke program, see section 3 | 4 | pass |
| `run_debug.sh` | Single core with JTAG module | Halt, resume, register, CSR and memory access, single step | 2 | pass |
| `run_rvfi.sh` | Lockstep SoC | Consistency of the retirement trace; both cores retire the same stream | 2 | pass |
| `run_seu.sh` | TMR SoC | 400 runs with random upsets without and 400 with the periodic repair | 4 | pass |

`run_debug.sh` and `run_rvfi.sh` print a heading that contains the word PASS, which counts as one of their two lines.
`./run_debug.sh neg` and `./run_rvfi.sh neg` are their negative controls: a wrong expected IDCODE, and a skipped count in the trace.

## 3. Directed tests

| Test | Covers |
| :--- | :--- |
| Lockstep, clean | Arithmetic, multiply and divide, branches, loads and stores of every size, CSR access, trap and return; the comparator stays quiet |
| Lockstep, forced fault | The `pc` of the second core is forced to a wrong value; the comparator must report it |
| TMR, clean | The same program; no report and no repair |
| TMR, forced fault | The `pc` of core 2 is forced to a wrong value from cycle 60 to the end; the result is right, core 2 is named, `uncorrectable` stays 0 |
| Debug | IDCODE, halt, `x1`, `misa` and `dpc`, write and read back of `x31`, memory write over the system bus, resume, one single step |
| Trace | Order counter, `x0` result, `pc` continuity across traps, instruction word against the memory |

## 4. RISC-V architecture tests

`riscv-arch-test` commit `ff048d2`. Every test compares its results with values computed by the Sail model. The tests ran on the voted
outputs, with the periodic repair off and with a repair every 10,000 cycles; both runs gave the same result.

| Group | Tests | Passed |
| :--- | :---: | :---: |
| I | 39 | 39 |
| M | 8 | 8 |
| Zmmul | 4 | 4 |
| Zaamo | 9 | 9 |
| Zalrsc | 2 | 2 |
| Zca | 26 | 26 |
| Zicsr | 6 | 6 |
| Zicntr | 2 | 2 |
| Zifencei | 1 | 1 |
| Exceptions | 7 | 7 |
| Interrupts | 12 | 12 |
| Machine-mode CSRs and trap return (Sm) | 29 | 29 |
| **Total** | **145** | **145** |

The same tests with random upsets, one every 1,500 to 3,000 clock cycles:

| Periodic repair | Seeds | Test runs | Passed | Reported double faults | Other |
| :--- | :---: | :---: | :---: | :---: | :---: |
| off | 5 | 725 | 703 | 22 | 0 |
| every 10,000 cycles | 5 | 725 | 712 | 13 | 0 |

## 5. Random programs against Spike

Each program runs at the same time on the TMR core and on Spike. After every instruction the bench compares the `pc`, the encoding, the
register result, the memory writes and the trap state, and at the end of the program the memory.

- **Generator** (`verif/spike/gen.h`): arithmetic, multiply and divide, atomics, LR/SC pairs, compressed code, branches, loops, calls, self-modifying
  code with `FENCE.I`, misaligned accesses, CSR accesses, `MRET`, `WFI`, illegal and random codes.
- **Interrupts:** timer, software and external lines change at random moments in three of four programs.
- **Memory:** always ready, where every core reads through its own port; or random wait states, with one memory on the voted ports.
- **Upsets:** one every 1,500 to 3,000 cycles, in two of the three cores and in the repair logic. The trap state is read from the first core.

| Run | Programs | Instructions | Traps | Interrupts | Upsets | Repairs | Reported double faults | Differences |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| Memory always ready | 2,000 | 20,000,000 | 584,538 | 1,371,909 | – | – | – | **0** |
| Random wait states | 2,000 | 20,000,000 | 579,938 | 1,413,772 | – | – | – | **0** |
| Upsets | 1,000 | 9,859,895 | 293,906 | 649,357 | 17,339 | 4,193 | 36 | **0** |
| Upsets, repair every 10,000 cycles | 1,000 | 9,911,237 | 295,300 | 653,017 | 17,613 | 5,675 | 20 | **0** |
| Upsets and wait states | 1,000 | 9,853,875 | 291,113 | 672,737 | 23,635 | 5,414 | 41 | **0** |

A program ends at a reported double fault.

Differences that the specification allows are accepted and counted (runs without upsets, 40,000,000 instructions):

| Accepted | Count |
| :--- | ---: |
| Misaligned `LR`, `SC` or atomic: misaligned exception instead of an access fault | 96,473 |
| `SC` fails after another store, atomic, trap or return since the `LR` | 30,525 |
| `mcycle` counts clock cycles | 16,435 |
| `marchid` is chosen by the implementation | 4,227 |
| `mtvec.MODE`: direct mode | 2,000 |
| `mip` shows the interrupt lines | 1,756 |

## 6. Upset test

`run_seu.sh` flips single bits in every register of the three cores (register file, CSRs, state machine, pipeline and multiplier registers) and of
the repair logic, one every 1,500 to 4,000 clock cycles. The program (`tests/seu/work.S`, 2,873 instructions) uses all registers, loads and stores of every
size, multiply, divide, atomics, LR/SC, compressed code and traps. Every run must

- retire the same instructions with the same results as without upsets;
- leave every restored register equal in the three cores after each repair;
- report a double fault if there was one, in at most 2 % of the runs, and keep all cores in use.

| Periodic repair | Runs | Upsets | Repairs | Wrong results | Registers unequal after a repair | Cores given up | Reported double faults |
| :--- | ---: | ---: | ---: | :---: | :---: | :---: | :---: |
| off | 12,000 | 56,330 | 15,645 | **0** | 0 | 0 | 56 |
| every 5,000 cycles | 12,000 | 58,241 | 35,843 | **0** | 0 | 0 | 46 |

All programs with a reported double fault still had the right result.

### Two upsets at the same time

Two cores that carry the same wrong bit, or make the same wrong decision, outvote the third. The test rounds during development counted these cases; at
110 MHz their upset rate corresponds to tens of thousands each second.

| RTL | Instructions against Spike, completed parts | Upsets | Programs with a reported double fault | Programs with an unreported error |
| :--- | ---: | ---: | ---: | ---: |
| `780bcfc`, published | 29,625,007 | 58,587 | 97 | 0 |
| `2021449` | 28,052,085 | 55,142 | 109 | 3 |
| `0b44b7c` | 27,586,076 | 54,251 | 113 | 1 |

## 7. Check of all instruction codes

Every 16-bit code and every 32-bit code (2^30) goes through the decode logic of one core of the TMR core, commit `314092a`. The illegal-instruction signal is compared
with a reference made from `riscv-opcodes` for RV32IMAC with Zicsr and Zifencei. The reference itself was compared with Spike for every code.

| Codes | Legal codes that trap | Other codes that run |
| :--- | :---: | :---: |
| All 16-bit codes | 0 | 0 |
| All 32-bit codes | 0 | 0 |

## 8. Planted faults

Each fault was planted in a copy of the repair logic; `run_seu.sh` must then fail.

| Planted fault | Runs | Found |
| :--- | ---: | :---: |
| A core that disagrees is not repaired | 200 | yes |
| The registers of one core are copied without a vote | 200 | yes |
| `x0` is left out of the list of registers | 200 | yes |
| `mepc` is left out | 200 | yes |
| `mcycleh` is left out | 200 | yes |
| The `pc` is left out | 200 | yes |
| The general registers are left out | 200 | yes |
| The state of the repair logic is taken from one of its three copies | 3,000 | yes |

## 9. Benchmarks on the board

Digilent Arty A7-100T, 110 MHz, benchmark SoC of [fpga/arty_bench](fpga/arty_bench/) with the TMR core, code and data in block RAM. The cycle counter of the
SoC times each run; a PC records when each line of the report arrives.

| | CoreMark 1.0 | Dhrystone 2.1 |
| :--- | :---: | :---: |
| Iterations | 5,500 | 500,000 |
| Clock cycles | 2,986,036,512 | 378,599,314 |
| Time from the cycle counter | 27.15 s | 3.44 s |
| Time measured by the PC | 27.15 s | 3.46 s |
| Score | 202.6 CoreMark | 82.7 DMIPS |
| Score per MHz | **1.842** | **0.752** |
| Result check | Checksums correct, "Correct operation validated" | "Correct operation validated" |

The scores are computed from the cycle counts and rounded.
Compiler options: `-march=rv32im_zicsr -O3`. The upset tests ran in simulation.

## 10. FPGA implementation

Vivado 2023.2, `xc7a100tcsg324-1`, after place and route: 110 MHz, setup slack +0.123 ns, hold slack +0.043 ns.

| Part | LUTs | Registers | DSP blocks | Block RAM (36 Kbit) |
| :--- | ---: | ---: | :---: | :---: |
| Core 0 / 1 / 2 | 2,217 / 2,228 / 2,225 | 887 / 887 / 888 | 4 / 4 / 4 | – |
| Repair logic with the comparison | 611 | 856 | – | – |
| **TMR core** | **7,435** | **3,518** | **12** | – |
| Whole SoC | 7,499 | 3,680 | 12 | 72 |

The block RAMs hold three copies of 64 KB program and 32 KB data memory.

## 11. Tool versions

| Round | Verilator | GCC | Tests | Result |
| :--- | :--- | :--- | :--- | :---: |
| Main round | 5.036 | 14.2.0 | All of this report | see section 1 |
| Versions of Ubuntu 24.04, as on GitHub, fresh clone of `314092a` | 5.020 | 13.2 | Repository regression | 4 / 4 |

## 12. Errors found and fixed

| Error | Covered by | Fixed in |
| :--- | :--- | :--- |
| An outvoted core stayed out of step; an upset in a second core then gave a wrong result or a stop | Runs with two upsets | `c067117` |
| Upset in the comparison registers during a repair was reported as uncorrectable | Upset test | `b15573c` |
| No repair when all three cores disagreed | Upset test | `6234f6a` |
| Wrong bits in rarely used registers stayed until a second upset | Spike comparison with upsets | `dd7479e` (periodic repair) |
| Trap values and multiplier start in the scalar core | Architecture tests and Spike comparison | `ad93a95` |

## 13. Reproducing the results

```bash
./run_tests.sh                          # section 2: Verilator, Python and a RISC-V GCC
JOBS=10 ./run_seu.sh 12000              # section 6
fpga/arty_bench/bench.sh -f 110         # section 9: Vivado and the board; -b dhrystone for Dhrystone
```

Sections 4 and 5: [verif/README.md](verif/README.md).
