<div align="center">

# MIST-ESR

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAC-green" alt="ISA"/>
  <img src="https://img.shields.io/badge/Extensions-Dual%20Lockstep%20%2B%20TMR-purple" alt="Extensions"/>
  <img src="https://img.shields.io/badge/Architecture-Fault--Tolerant%20%2F%20Safety-blue" alt="Architecture"/>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen?logo=google-chrome" alt="Visit or5.org"/></a>
</p>

</div>

A safety-critical **RV32IMAC** fault-tolerant core written in SystemVerilog. Built around redundant area-optimized multi-cycle cores, it provides Dual-Core Lockstep (DCLS) for immediate single-event upset (SEU) detection and Triple Modular Redundancy (TMR) with majority voting for transparent real-time fault masking in automotive, aerospace, and radiation-hardened environments.

![diagram](diagram.svg)

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zicsr` |
| **Microarchitecture** | Area-optimized multi-cycle FSM (`FETCH` → `EXEC` → `LOAD/MD` → `FETCH`), deterministic |
| **Safety Redundancy** | Dual-Core Lockstep (DCLS) detection & Triple Modular Redundancy (TMR) masking |
| **DCLS Comparator** | Cycle-by-cycle comparison of PC, fetch, memory requests, wdata, be, and retire bus |
| **Fault Reaction** | Single-cycle `lockstep_err` pulse + sticky latched `fault` status bit |
| **TMR Voting** | 2-of-3 bitwise majority voter on memory and control buses |
| **Privilege Modes** | Machine (M) |
| **Bus Interfaces** | Zero-latency tightly-coupled Harvard memories (64 KB IMEM, 64 KB DRAM, CLINT, tohost) |
| **Debug** | RISC-V External Debug via JTAG (debug spec 0.13.2, DTM + DM) |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **Dual-Core Lockstep Detection:** Core 0 (primary) and Core 1 (checker) run the same instruction stream on identical inputs while a comparator inspects all bus operations every cycle
- **Immediate Divergence Trapping:** Any mismatch on fetch address, memory address, byte enables, store data, or retirement asserts `lockstep_err` and latches a sticky `fault` alarm
- **TMR Fault Masking:** Three redundant cores run in parallel and a bitwise 2-of-3 majority voter filters single-core corruption without interrupting the system
- **Deterministic, Zero-Hazard Execution:** Simple multi-cycle FSM with no pipeline hazards, forwarding paths, or speculative side-channels, which keeps the verification state space small
- **Full Compressed Coverage:** Native 16-bit RISC-V `C` extension support
- **Clean Synthesizable RTL:** Pure SystemVerilog with no proprietary IP, verified across Icarus Verilog, Verilator, and Vivado

---

## Resource Utilization

Synthesized and implemented using **AMD Vivado** targeting the **Arty A7-100T** (`xc7a100tcsg324-1`) evaluation board.

| Configuration | LUTs | BRAM | DSP |
| :--- | :---: | :---: | :---: |
| **MIST-ESR Core** (OOC) | 4,687 | 0 | 12 |

---

## Benchmark Metrics

Measured on FPGA **Arty A7-100T** with the lockstep comparator active and zero divergence.

| Benchmark | FPGA (Arty A7-100T @ 25 MHz) |
| :--- | :--- |
| **CoreMark 1.0** (10 iter) | **1.31 CoreMark/MHz** |
| **Dhrystone 2.1** (1,000 runs) | **0.451 DMIPS/MHz** |

Detailed results: **[tests.md](tests.md)**

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation |
| **Icarus Verilog** | 12.0 or later | Core simulation (`iverilog` / `vvp`) |
| **Python** | 3.10 or later | Test-program builders and co-simulation |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling firmware and test programs |
| **Vivado** | 2023.2 *(optional)* | FPGA synthesis and implementation for Digilent Arty A7-100T (xc7a100tcsg324-1) |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A single top-level **Makefile** covers the most common workflows. For fine-grained control every action is also available directly through `build.sh`.

### Makefile targets

```bash
make              # compile RTL + run Lockstep & TMR simulations
make test         # full regression check against tests/expected.txt
make clean        # remove simulation and build artifacts
make help         # list all targets
```

### All `build.sh` actions

```bash
./build.sh sim        # Lockstep and TMR clean & fault-injected simulations
./build.sh clean      # remove build and simulation artifacts
./run_tests.sh        # full regression battery checked against tests/expected.txt
```

For in depth results and per-test details: **[tests.md](tests.md)**.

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

A fault in any single core is filtered instantly in hardware with zero latency penalty.

### Memory Map

| Address Range | Size | Access | Description |
| :--- | :---: | :---: | :--- |
| `0x0000_0000 – 0x0000_FFFF` | 64 KB | R/W | Unified Instruction/Data Memory |
| `0x0200_BFF0` | 4 B | R/W | CLINT `minstret` / instruction counter |
| `0x0200_BFF8` | 8 B | R/W | CLINT `mtime` timer register |
| `0x2000_0000` | 4 B | W | `tohost` simulation control mailbox |
| `0x5C00_0000` | 4 B | W | Simulation UART (character console out) |
| `0x8000_0000 – 0x8000_FFFF` | 64 KB | R/W | Mirrored DRAM Region |

---

## Repository Layout

```
MIST-ESR/
├── Makefile                    top-level build & test entry point
├── build.sh                    fine-grained simulation & test driver
├── tests.md                    comprehensive verification & test report
├── rtl/
│   ├── mist_esr_soc.sv         Dual-Core Lockstep (DCLS) safety SoC
│   ├── mist_esr_tmr_soc.sv     Triple Modular Redundancy (TMR) safety SoC
│   └── mist_esr_isa_soc.sv     lockstep SoC used for ISA evaluation
├── shared/                     MIST-ES core and shared leaf cells (ALU, CSR, MulDiv, ImmGen, RVC, PMP)
├── tb/                         testbenches (lockstep + SEU injection, TMR voting, ISA driver)
├── tests/                      regression test baseline (expected.txt)
├── programs/                   assembly test builders
├── sw/                         firmware, binary-to-hex utilities, linker script
└── tools/                      toolchain scripts (bin2hex.py)
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
