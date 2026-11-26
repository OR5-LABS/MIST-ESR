<div align="center">

# MIST-ESR

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMC-green" alt="ISA"/>
  <img src="https://img.shields.io/badge/Extensions-Dual%20Lockstep%20%2B%20TMR-purple" alt="Extensions"/>
  <img src="https://img.shields.io/badge/Architecture-Fault--Tolerant%20%2F%20Safety-blue" alt="Architecture"/>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen?logo=google-chrome" alt="Visit or5.org"/></a>
</p>

</div>

A high-reliability, safety-critical **RV32IMC** fault-tolerant processor subsystem in synthesizable SystemVerilog. Built around redundant area-optimized multi-cycle cores, MIST-ESR provides Dual-Core Lockstep (DCLS) for immediate single-event upset (SEU) error detection and Triple Modular Redundancy (TMR) with majority voting for transparent real-time fault masking in automotive (ISO 26262 ASIL-D), aerospace (DO-254 DAL-A), and radiation-hardened environments.

<!-- Architectural diagram on hold per project roadmap -->

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMC_Zicsr` |
| **Microarchitecture** | Area-optimized deterministic multi-cycle FSM (`FETCH` → `EXEC` → `LOAD/MD` → `FETCH`) |
| **Safety Redundancy** | Dual-Core Lockstep (DCLS) error detection & Triple Modular Redundancy (TMR) fault masking |
| **DCLS Comparator** | Real-time cycle-by-cycle comparison of PC, fetch, memory requests, wdata, be, and retire bus |
| **Fault Reaction** | Single-cycle `lockstep_err` pulse + sticky latched `fault` status bit |
| **TMR Voting** | 2-of-3 bitwise majority voter on memory and control busses (zero software interruption) |
| **Privilege Modes** | Machine (M) privilege mode |
| **Bus Interfaces** | Zero-latency tightly-coupled Harvard memories (64 KB IMEM, 64 KB DRAM, CLINT, tohost) |
| **Debug** | RISC-V External Debug via JTAG (debug spec 0.13.2, DTM + DM) |
| **Arch Compliance** | Official Berkeley `riscv-tests` suite (51/51 PASS) with lockstep comparator active |
| **Simulation Engine** | Cycle-accurate Verilator 5.x harness |
| **Target FPGA** | AMD Xilinx Artix-7 100T (Digilent Arty A7) |

---

## Features

- **Dual-Core Lockstep (DCLS) Error Detection:** Core 0 (Primary) and Core 1 (Checker) execute the exact same instruction stream on identical inputs. A dedicated comparator inspects all internal state transitions and bus operations cycle-by-cycle.
- **Immediate Divergence Trapping:** Any bit-flip or transient mismatch on fetch address, memory address, byte enables, store data, or instruction retirement immediately asserts `lockstep_err` and latches a sticky `fault` alarm.
- **Triple Modular Redundancy (TMR) Fault Masking:** In TMR configuration, three redundant cores operate in parallel. A bitwise 2-of-3 majority voter transparently filters out single-core corruptions without interrupting system operation.
- **Deterministic, Zero-Hazard Microarchitecture:** Simple multi-cycle FSM execution eliminates complex pipeline hazard states, forwarding paths, and speculative side-channels, drastically reducing verification state space.
- **Full Standard Compressed Coverage:** Native support for the standard 16-bit RISC-V compressed extension (`C`), doubling instruction fetch density.
- **Verilator-First Simulation Infrastructure:** Modernized build scripts and cycle-accurate Verilator harnesses for smoke testing, SEU fault injection, Berkeley ISA compliance, and standard benchmarks.
- **Clean Synthesizable RTL:** Pure SystemVerilog design with no proprietary IP cores or vendor-locked primitives.

---

## Resource Utilization

Synthesized and implemented with **AMD Vivado** targeting the **Digilent Arty A7-100T** FPGA (`xc7a100tcsg324-1`).

| Component / Target | Slice LUTs | Logic LUTs | Memory LUTs | Registers (FF) | DSP48E1 | Block RAM | LUT Utilization |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **MIST-ESR Core (OOC)** | **4,687** | 4,639 | 48 | **1,043** | **12** | **0** | **7.4%** |

## Benchmark Metrics

Measured in cycle-accurate Verilator simulation and bare-metal execution on physical FPGA silicon targeting the **Digilent Arty A7-100T** (`xc7a100tcsg324-1`).

| Benchmark | Simulation (Verilator) | FPGA (Arty A7-100T @ 50 MHz) |
| :--- | :--- | :--- |
| **CoreMark 1.0** (10 iterations) | **1.2841 CoreMark/MHz** (~1.28) (778,729.0 cycles/iter, CRC Validated) | **1.31 CoreMark/MHz** (65.57 CoreMark, 762,519.8 cycles/iter, CRC Validated) |
| **Dhrystone 2.1** (1,000 runs) | **0.467 DMIPS/MHz** (CPI = 2.471, 822 Dhrystones/sec/MHz) | **0.447 DMIPS/MHz** (22.35 DMIPS, 786 Dhrystones/sec/MHz) |

*Lockstep Verification Note:* Both CoreMark and Dhrystone were executed with the dual-core lockstep comparator actively evaluating all memory and retire operations with **zero comparator divergence**.

```bash
# Run CoreMark simulation
cd coremark && ./run_coremark_10.sh

# Run Dhrystone simulation
cd dhrystone && ./run_dhrystone.sh

# Build & run benchmarks on physical Arty A7-100T FPGA
cd coremark && ./run_coremark_arty.sh
cd dhrystone && ./run_dhrystone_arty.sh
```

Detailed results, compiler flags, and methodology: **[benchmark.md](benchmark.md)**

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation for benchmarks & verification |
| **Icarus Verilog** | 12.0 or later | Core simulation (`iverilog` / `vvp`) |
| **Python** | 3.10 or later | Test-program builders, co-simulation, report generation |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling firmware, test suites, and benchmarks |
| **Vivado** | 2023.2 *(optional)* | FPGA synthesis and implementation for Arty A7 |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A top-level **Makefile** covers standard workflows. For fine-grained simulation control, every action is also accessible via `build.sh`.

### Makefile targets

```bash
make              # compile RTL + run Lockstep & TMR simulations via Verilator
make sim          # run Lockstep and TMR clean and fault-injected runs
make coremark     # run CoreMark 1.0 benchmark (10 iterations via Verilator)
make dhrystone    # run Dhrystone 2.1 benchmark (1,000 runs via Verilator)
make bench        # run complete benchmark suite (CoreMark + Dhrystone)
make isa          # run official Berkeley riscv-tests ISA suites (RV32IMC)
make test         # full regression check against tests/expected.txt
make clean        # remove simulation and build artifacts
make help         # list all targets
```

### All `build.sh` actions

```bash
./build.sh sim            # run Lockstep and TMR clean & fault-injected simulations
./run_isa.sh              # run official Berkeley riscv-tests ISA suite on DCLS SoC
./run_tests.sh            # automated test battery gate against tests/expected.txt
./build.sh clean          # remove build and simulation artifacts
```

### What each test covers

| Test | Target | What it covers |
| :--- | :--- | :--- |
| `Lockstep Clean Run` | `make sim` (`./build.sh sim`) | Dual-core lockstep clean baseline execution (`tohost=1`) |
| `Lockstep SEU Injection` | `make sim` (`./build.sh sim`) | Mid-run PC corruption caught at cycle 61 (`fault=1`) |
| `TMR Clean Run` | `make sim` (`./build.sh sim`) | 3-core majority voting baseline execution (`tohost=1`) |
| `TMR SEU Injection` | `make sim` (`./build.sh sim`) | Core 2 PC corruption masked by voter (`tohost=1`) |
| `ISA Compliance` | `make isa` (`./run_isa.sh`) | Berkeley `riscv-tests` (`ui`, `um`, `uc`) on DCLS SoC |
| `Regression Gate` | `make test` (`./run_tests.sh`) | Full battery verification against `tests/expected.txt` |

Full pass/fail results, logs, and per-test details: **[tests_report.md](tests_report.md)**.

---

## RISC-V Architectural Compliance

MIST-ESR is verified against the official **Berkeley ISA compliance suite** (`riscv-tests`), running through high-performance Verilator simulation with the dual-core lockstep comparator active on every retired cycle.

### Official Berkeley ISA Tests (`riscv-tests`)

```bash
./run_isa.sh                        # run all 51 compliance tests via Verilator
```

| Suite | Scope / Instructions | Tests Passing / Total |
| :--- | :--- | :---: |
| `rv32ui` | Base Integer (ADDI, LUI, branches, loads, stores, shifts) | 42 / 42 |
| `rv32um` | Multiply & Divide (MUL, MULH, MULHSU, MULHU, DIV, DIVU, REM, REMU) | 8 / 8 |
| `rv32uc` | 16-bit Compressed Instructions (`rvc`) | 1 / 1 |
| **Total** | | **51 / 51 (100% Passing)** |

---

## Fault Tolerance & Safety Diagnostics

### Dual-Core Lockstep (DCLS) Comparator Signals

The comparator samples signals continuously every rising clock edge:
```verilog
lockstep_err = !rst && (
    (i_addr0 != i_addr1) || (d_addr0 != d_addr1) || (d_re0 != d_re1) ||
    (d_we0   != d_we1)   || (d_be0   != d_be1)   || (d_wdata0 != d_wdata1) ||
    (rv0     != rv1)     || (rpc0    != rpc1)    || (rin0     != rin1) ||
    (rwe0    != rwe1)    || (rrd0    != rrd1)    || (rval0    != rval1)
);
```

### Triple Modular Redundancy (TMR) Majority Voter

For each bus signal bit `S`, the voted output `V` is computed as:
$$V = (S_0 \land S_1) \lor (S_1 \land S_2) \lor (S_0 \land S_2)$$
A fault in any single core is filtered instantly in hardware with zero latency penalties.

### Memory Map

| Address Range | Size | Access | Description |
| :--- | :---: | :---: | :--- |
| `0x0000_0000 - 0x0000_FFFF` | 64 KB | R/W | Unified Instruction/Data Memory |
| `0x0200_BFF0` | 4 B | R/W | CLINT `minstret` / instruction counter |
| `0x0200_BFF8` | 8 B | R/W | CLINT `mtime` timer register |
| `0x2000_0000` | 4 B | W | Mailbox `tohost` simulation control |
| `0x5C00_0000` | 4 B | W | Simulation UART (character console out) |
| `0x8000_0000 - 0x8000_FFFF` | 64 KB | R/W | Mirrored DRAM Region |

---

## Repository Layout

```
MIST-ESR/
├── Makefile                    top-level build & test automation entry point
├── README.md                   core overview, specifications, and documentation
├── benchmark.md                detailed performance benchmarks (CoreMark, Dhrystone)
├── tests_report.md             complete verification & compliance test report
├── build.sh                    Verilator-based Lockstep & TMR test runner
├── run_isa.sh                  Verilator-based Berkeley ISA compliance runner
├── run_tests.sh                automated regression test driver
├── rtl/                        core synthesizable SystemVerilog RTL
│   ├── mist_esr_soc.sv         Dual-Core Lockstep (DCLS) safety SoC
│   ├── mist_esr_tmr_soc.sv     Triple Modular Redundancy (TMR) safety SoC
│   └── mist_esr_isa_soc.sv     compliance evaluation lockstep SoC
├── shared/                     vendored processor IP & leaf cells
│   ├── mist_es/rtl/            MIST-ES RV32IMC core implementation
│   └── three_sipp_esr/rtl/     ALU, CSR, MULDIV, ImmGen, RVC, PMP
├── bench/                      cycle-accurate Verilator benchmark suite & reporting
│   ├── Makefile                benchmark harness build rules
│   ├── common/                 bare-metal runtime (crt0.S, printf.c, bench.ld)
│   ├── coremark/               CoreMark 1.0 bare-metal port
│   ├── dhrystone/              Dhrystone 2.1 bare-metal port
│   ├── results/                execution logs and performance reports
│   └── verilator/              cycle-accurate bench_top wrapper & C++ harness
├── tb/                         SystemVerilog simulation testbenches
│   ├── tb_mist_esr.sv          Lockstep clean & SEU injection testbench
│   ├── tb_mist_esr_tmr.sv      TMR majority voting & SEU masking testbench
│   └── tb_mist_esr_isa.sv      Berkeley ISA test driver with lockstep checking
├── tests/                      regression baselines (expected.txt)
└── tools/                      toolchain scripts (bin2hex.py)
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
