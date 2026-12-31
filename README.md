<div align="center">

# MIST-ESR

**A fault-tolerant RV32IMAC multi-cycle core with dual lockstep for fault detection and triple modular redundancy for fault masking and register repair**

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAC-orange" alt="ISA"/>
  <img src="https://img.shields.io/badge/Pipeline-Multi--cycle-purple" alt="Pipeline"/>
  <img src="https://img.shields.io/badge/CoreMark%2FMHz-1.84-0969da" alt="CoreMark/MHz"/>
  <img src="https://img.shields.io/badge/DMIPS%2FMHz-0.75-0969da" alt="DMIPS/MHz"/>
  <img src="https://img.shields.io/badge/Artix--7-110%20MHz-0969da" alt="Artix-7 clock"/>
  <a href="https://github.com/OR5-LABS/MIST-ESR/actions/workflows/ci.yml"><img src="https://github.com/OR5-LABS/MIST-ESR/actions/workflows/ci.yml/badge.svg" alt="CI"/></a>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen" alt="or5.org"/></a>
</p>

</div>

![Block diagram of MIST-ESR: two cores in lockstep with a comparator, and three cores with voter and register repair](diagram.svg)

## Overview

MIST-ESR combines copies of one RV32IMAC core. The lockstep SoC runs two copies and reports the cycle in which their outputs differ.
The TMR core runs three copies, takes the majority of their outputs, and then repairs the registers of the copy that disagreed while
the memories stay as they are.

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zicsr_Zifencei`, counters `cycle` and `instret` |
| **Microarchitecture** | Multi-cycle, one instruction at a time |
| **Lockstep** | Two cores; fetch address, memory request and retired instruction compared in every cycle |
| **TMR** | Three cores; 2-of-3 bitwise vote on the memory and retirement outputs |
| **Repair** | All registers voted and rewritten in the three cores, about 280 clock cycles for each repair |
| **Privilege modes** | Machine (M) |
| **Interrupts** | Machine timer, software and external inputs of the TMR core |
| **Memory interface** | Separate synchronous instruction and data ports with a wait input |
| **Debug** | JTAG debug module (debug spec 0.13.2) for the single core in `shared/`; the TMR repair uses the debug port of its cores |
| **Target FPGA** | Digilent Arty A7-100T |

## Features

- **Fault masking:** a wrong output of one core is outvoted in the same cycle; writes to memory are always voted
- **Register repair:** `x1` to `x31`, the trap registers, the counters and the `pc` are voted and written back to all three cores
- **Periodic repair:** the same repair runs every 2^20 clock cycles (parameter `SCRUB`) and removes wrong bits that have not reached an output
- **Fault reports:** which core disagreed, repair in progress, core given up, no majority
- **Protected repair logic:** its state is kept three times and voted
- **Own read ports:** each core can read its own copy of the memories, for a high clock
- **Plain SystemVerilog** without proprietary IP

## Performance

TMR core. Measured on the Digilent Arty A7-100T with code and data in on-chip block RAM, GCC 14.2.0. Benchmark design and commands: [fpga/arty_bench](fpga/arty_bench/).

| Benchmark | Per MHz | At 110 MHz |
| :--- | :---: | :---: |
| CoreMark, `rv32im` | **1.842 CoreMark/MHz** | 202.6 CoreMark |
| Dhrystone 2.1 | **0.752 DMIPS/MHz** | 82.7 DMIPS |

## FPGA Implementation

TMR core (three cores, voter, repair) in the benchmark SoC, placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1`.

| | |
| :--- | :---: |
| Clock | 110 MHz |
| LUTs | 7,435 |
| Registers | 3,518 |
| DSP blocks | 12 |
| Block RAM of the SoC (36 Kbit) | 72: three copies of 64 KB program and 32 KB data memory |

## Verification

| Method | Result |
| :--- | :--- |
| RISC-V architecture tests, Sail reference | **145 / 145** |
| Random programs compared with Spike | 40,000,000 instructions, 0 differences |
| Random programs compared with Spike, with 58,587 register upsets | 29,625,007 instructions, 0 unreported differences |
| Upset test: 24,000 runs with 114,571 register upsets | 51,488 repairs, 0 wrong results |

Full report: [tests.md](tests.md)

## Getting Started

### Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| Verilator | 5.020 or later | Simulation |
| Python | 3.10 or later | Test-program builders |
| RISC-V GCC | 13.2 or later, `riscv-none-elf-*` or `riscv64-unknown-elf-*` | Test programs and firmware |
| Vivado | 2023.2 | FPGA builds |

`RISCV_TC=/path/to/toolchain/bin` selects a toolchain that is not on `PATH`.

### Build and test

```bash
./build.sh sim        # lockstep and TMR, without and with a forced fault
./run_debug.sh        # JTAG debugging of the core
./run_rvfi.sh         # retirement trace of both lockstep cores
./run_seu.sh          # random upsets in the registers of the TMR cores and the repair logic
./run_tests.sh        # all of these, compared with tests/expected.txt
./build.sh clean      # remove simulation files
```

## Integration

Top modules: `rtl/mist_esr_tmr.sv` (TMR core with the ports of one core), `rtl/mist_esr_tmr_soc.sv` (with memories) and
`rtl/mist_esr_soc.sv` (lockstep, with memories). Parameters of the TMR core: `RESET_PC` (default 0) and `SCRUB` (default 2^20 cycles, 0 = no periodic repair).

| Signal | Module | Meaning |
| :--- | :--- | :--- |
| `lockstep_err`, `fault` | Lockstep | The outputs of the two cores differ; pulse and sticky bit |
| `fault_corrected`, `fault_core` | TMR | A core was outvoted, and which one |
| `repairing` | TMR | The cores are stopped for a repair |
| `core_failed` | TMR | A core needed a fourth repair without 1,024 good cycles in between; it stays outvoted |
| `uncorrectable`, `fault_unc` | TMR | The cores have no majority; pulse and sticky bit |

| Address of the SoCs | Size | Access | Use |
| :--- | :---: | :---: | :--- |
| `0x0000_0000` | 32 KB | R | Instruction memory, readable as data |
| `0x2000_0000` | 4 B | W | `tohost` simulation mailbox |
| `0x8000_0000` | 32 KB | R/W | Data memory |

Comparator, vote and repair sequence: [docs/design-notes.md](docs/design-notes.md).

## Repository Layout

```
MIST-ESR/
├── rtl/
│   ├── mist_esr_tmr.sv         three cores, voter and repair, with the ports of one core
│   ├── mist_esr_repair.sv      comparison and repair controller
│   ├── mist_esr_tmr_soc.sv     the TMR core with memories
│   ├── mist_esr_soc.sv         dual lockstep SoC
│   └── mist_esr_isa_soc.sv     lockstep SoC with one memory for code and data
├── shared/mist_es/rtl/         MIST-ES core with atomics, and its units
├── tb/                         testbenches: lockstep, TMR, debug, retirement trace
├── tests/                      expected results, random upset test (seu/)
├── verif/                      architecture tests and comparison with Spike
├── fpga/arty_bench/            benchmark SoC for the Arty A7-100T
├── docs/                       design notes
├── programs/                   builder of the smoke test
└── sw/, tools/                 bin2hex.py: binary to hex file
```

## Documentation

- [tests.md](tests.md): test report
- [docs/design-notes.md](docs/design-notes.md): microarchitecture, comparison, vote and repair
- [verif/README.md](verif/README.md): architecture tests and comparison with Spike
- [fpga/arty_bench/README.md](fpga/arty_bench/README.md): benchmarks on the board

## License

Released under the [MIT License](LICENSE).
