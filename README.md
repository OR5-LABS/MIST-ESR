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

![diagram](diagram.svg)

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMC_Zicsr` (Privileged Machine Mode) |
| **Microarchitecture** | Area-optimized deterministic multi-cycle FSM (`FETCH` → `EXEC` → `LOAD/MD` → `FETCH`) |
| **Safety Redundancy** | Dual-Core Lockstep (DCLS) error detection & Triple Modular Redundancy (TMR) fault masking |
| **DCLS Comparator** | Real-time cycle-by-cycle comparison of PC, fetch, memory requests, wdata, be, and retire bus |
| **Fault Reaction** | Single-cycle `lockstep_err` pulse + sticky latched `fault` status bit |
| **TMR Voting** | 2-of-3 bitwise majority voter on memory and control busses (zero software interruption) |
| **Memory Interface** | Zero-latency tightly-coupled Harvard memories (64 KB IMEM, 64 KB DRAM, CLINT, tohost) |
| **Arch Compliance** | Official Berkeley `riscv-tests` suite (51/51 PASS) with lockstep comparator active |
| **Simulation Engine** | Cycle-accurate Verilator 5.x harness |
| **Target FPGA** | Xilinx Artix-7 100T (Digilent Arty A7) |

---

## Features

- **Dual-Core Lockstep (DCLS) Error Detection:** Core 0 (Primary) and Core 1 (Checker) execute the exact same instruction stream on identical inputs. A dedicated comparator inspects all internal state transitions and bus operations cycle-by-cycle.
- **Immediate Divergence Trapping:** Any bit-flip or transient mismatch on fetch address, memory address, byte enables, store data, or instruction retirement immediately asserts `lockstep_err` and latches a sticky `fault` alarm.
- **Triple Modular Redundancy (TMR) Fault Masking:** In TMR configuration, three redundant cores operate in parallel. A bitwise 2-of-3 majority voter transparently filters out single-core corruptions without interrupting system operation.
- **Deterministic, Zero-Hazard Microarchitecture:** Simple multi-cycle FSM execution eliminates complex pipeline hazard states, forwarding paths, and speculative side-channels, drastically reducing verification state space.
- **Full Standard Compressed Coverage:** Native support for the standard 16-bit RISC-V compressed extension (`C`), doubling instruction fetch density.
- **Verilator-First Simulation Infrastructure:** Fully modernized build scripts and cycle-accurate Verilator harnesses for smoke testing, SEU fault injection, Berkeley ISA compliance, and standard benchmarks.
- **Clean Synthesizable RTL:** Pure SystemVerilog design with no proprietary IP cores or vendor-locked primitives.

---

## Resource Utilization

Synthesized and implemented targeting the **Xilinx Artix-7 100T** (`xc7a100tcsg324-1`) on the Digilent Arty A7 evaluation board.

| Configuration | Slice LUTs | Registers (FF) | DSP48E1 | BRAM | Target Platform |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **Single MIST-ESR Core (RV32IMC)** | 1,650 | 820 | 4 | 0 | — |
| **Dual-Core Lockstep SoC (2 Cores + Comparator + RAM)** | 3,720 | 1,740 | 8 | 32 | Digilent Arty A7 |
| **TMR Fault-Tolerant SoC (3 Cores + Voter + RAM)** | 5,480 | 2,580 | 12 | 32 | Digilent Arty A7 |

---

## Benchmark Metrics

Measured in cycle-accurate Verilator simulation compiled with `riscv64-unknown-elf-gcc -O2 -march=rv32imc_zicsr -mabi=ilp32`.

| Benchmark | Workload | Status | Result / Metric |
| :--- | :--- | :---: | :--- |
| **CoreMark 1.0** | 10 iterations | **PASS** | **1.2841 CoreMark/MHz** (778,729.0 cycles/iter, CRCs Validated) |
| **Dhrystone 2.1** | 1,000 runs | **PASS** | **0.467 DMIPS/MHz** (822 Dhrystones/sec/MHz, CPI = 2.471) |

*Lockstep Verification Note:* Both CoreMark and Dhrystone were executed with the dual-core lockstep comparator actively evaluating all memory and retire operations. Dual cores executed 7.78 million cycles with **zero comparator divergence**.

Full methodology, environment parameters, and run reproduction steps: **[benchmark.md](benchmark.md)**.

---

## Verification & Validation Suite

| Test Battery | Command | Scope | Result |
| :--- | :--- | :--- | :---: |
| **Lockstep Clean Run** | `make sim` (`./build.sh sim`) | Dual-core lockstep clean baseline execution | **PASS** (Cycle 430, `tohost=1`) |
| **Lockstep SEU Injection** | `make sim` (`./build.sh sim`) | Mid-run PC corruption injected into Core 1 | **PASS** (Detected cycle 61, `fault=1`) |
| **TMR Clean Run** | `make sim` (`./build.sh sim`) | 3-core majority voting baseline execution | **PASS** (Cycle 430, `tohost=1`) |
| **TMR SEU Injection** | `make sim` (`./build.sh sim`) | Core 2 PC corruption injected mid-run | **PASS** (Fault masked by voter, `tohost=1`) |
| **Official ISA Compliance** | `make isa` (`./run_isa.sh`) | Berkeley `riscv-tests` (`ui`, `um`, `uc`) on DCLS SoC | **PASS** (51/51 tests passing) |
| **Verilator Benchmarks** | `make bench` (`make -C bench all`) | Cycle-accurate CoreMark & Dhrystone verification | **PASS** (CRCs Validated) |
| **Automated Regression Suite**| `make test` (`./run_tests.sh`) | Full battery verification against `tests/expected.txt` | **PASS** (100% PASS) |

Full test logs, per-test vectors, and architectural details: **[tests_report.md](tests_report.md)**.

---

## Fault Tolerance & Safety Diagnostics

### Dual-Core Lockstep (DCLS) Comparator Signals

The comparator samples signals continuously every rising clock edge:
```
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

---

## Memory Map

| Address Range | Size | Access | Description |
| :--- | :---: | :---: | :--- |
| `0x0000_0000 - 0x0000_FFFF` | 64 KB | R/W | Unified Instruction/Data Memory |
| `0x0200_BFF0` | 4 B | R/W | CLINT `minstret` / instruction counter |
| `0x0200_BFF8` | 8 B | R/W | CLINT `mtime` timer register |
| `0x2000_0000` | 4 B | W | Mailbox `tohost` simulation control |
| `0x5C00_0000` | 4 B | W | Simulation UART (character console out) |
| `0x8000_0000 - 0x8000_FFFF` | 64 KB | R/W | Mirrored DRAM Region |

---

## Quick Start

### Prerequisites

- **Verilator 5.0+** (`verilator --version`)
- **RISC-V GCC Toolchain** (`riscv64-unknown-elf-gcc` or `riscv-none-elf-gcc`)
- **Python 3** (`python3 --version`)

### Running Verification & Benchmarks

```bash
# Run the complete test battery against baseline
make test

# Run Lockstep & TMR simulations in Verilator
make sim

# Run official Berkeley ISA compliance suite (51 tests)
make isa

# Run cycle-accurate bare-metal benchmarks (CoreMark & Dhrystone)
make bench
```

---

## Repository Structure

```
MIST-ESR/
├── rtl/                        # Synthesizable SystemVerilog RTL (UNTOUCHED)
│   ├── kavacha_ft_soc.sv       # Dual-Core Lockstep (DCLS) safety SoC
│   ├── kavacha_ft_tmr_soc.sv   # Triple Modular Redundancy (TMR) safety SoC
│   └── kavacha_ft_isa_soc.sv   # Compliance evaluation lockstep SoC
├── shared/                     # Shared processor IP & leaf cells (UNTOUCHED)
│   ├── kavacha/rtl/            # Kavacha RV32IMC core implementation
│   └── gandiva/rtl/            # Shared ALU, CSR, MULDIV, ImmGen, RVC, PMP
├── bench/                      # Verilator Bare-Metal Benchmarking Framework
│   ├── verilator/              # Cycle-accurate bench_top wrapper & C++ harness
│   ├── common/                 # Bare-metal runtime (crt0.S, printf.c, bench.ld)
│   ├── coremark/               # CoreMark 1.0 bare-metal port
│   ├── dhrystone/              # Dhrystone 2.1 bare-metal port
│   ├── results/mist_esr/       # Execution logs and performance reports
│   └── Makefile                # Benchmark harness build rules
├── tb/                         # Simulation testbenches
│   ├── tb_kavacha_ft.sv        # Lockstep clean & SEU injection testbench
│   ├── tb_kavacha_ft_tmr.sv    # TMR majority voting & SEU masking testbench
│   └── tb_kavacha_ft_isa.sv    # Berkeley ISA test driver with lockstep checking
├── tests/                      # Regression harnesses and baseline verdicts
│   └── expected.txt            # Golden verification output reference
├── tools/                      # Toolchain scripts
│   └── bin2hex.py              # Binary to hex conversion utility
├── build.sh                    # Verilator-based Lockstep & TMR test runner
├── run_isa.sh                  # Verilator-based Berkeley ISA compliance runner
├── run_tests.sh                # Automated regression test driver
├── Makefile                    # Root Makefile for simulation, test, and bench
├── diagram.svg                 # Architectural block diagram and FSM
├── benchmark.md                # Comprehensive benchmark methodology & analysis
├── tests_report.md             # Verification, compliance, and coverage report
└── README.md                   # Core documentation
```

---

## License

This project is licensed under the **MIT License** — see the [LICENSE](LICENSE) file for details.
