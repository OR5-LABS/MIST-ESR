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

A fault-tolerant **RV32IMAC** core: two copies in lockstep detect a fault, three copies with majority voting mask it and then repair the copy that was hit.

![diagram](diagram.svg)

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zicsr_Zifencei_Zicntr` |
| **Microarchitecture** | Area-optimized multi-cycle FSM (`FETCH` → `EXEC` → `LOAD/MD` → `FETCH`), deterministic |
| **Safety Redundancy** | Dual-Core Lockstep (DCLS) detection & Triple Modular Redundancy (TMR) masking |
| **DCLS Comparator** | Comparison of fetch address, memory request and retired instruction in every cycle |
| **Fault Reaction (DCLS)** | `lockstep_err` in the same cycle and a sticky `fault` bit; the SoC reports and does not stop the cores |
| **TMR Voting** | 2-of-3 bitwise majority voter on all outputs |
| **TMR Repair** | All registers are voted and rewritten in the three cores, about 280 clock cycles for each repair |
| **Privilege Modes** | Machine (M) |
| **Bus Interfaces** | Separate synchronous instruction and data ports with a wait input (`mist_esr_tmr`) |
| **Debug** | RISC-V External Debug via JTAG (debug spec 0.13.2, DTM + DM) |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **Same instruction stream:** all copies of the core receive identical inputs, and the comparator checks every cycle
- **Small state space:** no forwarding paths and no speculation
- **Plain SystemVerilog** without proprietary IP

---

## Size and speed

TMR core (three cores, voter and repair) on the Digilent Arty A7-100T, measured with Vivado 2023.2 and on the board.

| | |
| :--- | :--- |
| **Clock** | 110 MHz |
| **CoreMark** | 1.841 CoreMark/MHz (202.6 at 110 MHz) |
| **Dhrystone** | 0.751 DMIPS/MHz (82.6 DMIPS at 110 MHz) |
| **LUTs / flip-flops / DSP** | 7,435 / 3,518 / 12 |
| **Block RAM** | three copies of the memories, one for each core |

Test methods and results: **[tests.md](tests.md)**

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation |
| **Icarus Verilog** | 12.0 or later | Core simulation (`iverilog` / `vvp`) |
| **Python** | 3.10 or later | Test-program builders and co-simulation |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling firmware and test programs |
| **Vivado** | 2023.2 *(optional)* | FPGA builds |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

```bash
./build.sh sim        # lockstep and TMR, without and with an injected fault
./run_seu.sh          # random upsets in every register of the TMR cores and the repair logic
./build.sh clean      # remove build and simulation artifacts
./run_tests.sh        # full regression battery checked against tests/expected.txt
```

`make` runs the smoke test; `make help` lists the shortcuts for the other scripts.

---

## Fault Tolerance & Safety Diagnostics

### Dual-Core Lockstep (DCLS) Comparator Signals

The comparator samples signals continuously every rising clock edge:

```verilog
wire req0 = d_re0 | d_we0;
assign lockstep_err = !rst && (
    (i_en0 != i_en1) || (d_re0 != d_re1) || (d_we0 != d_we1) || (rv0 != rv1) ||
    (i_en0 && i_addr0 != i_addr1) || (req0 && (d_addr0 != d_addr1 || d_be0 != d_be1)) || (d_we0 && d_wdata0 != d_wdata1) ||
    (rv0 && (rpc0 != rpc1 || rin0 != rin1 || rwe0 != rwe1)) || (rv0 && rwe0 && (rrd0 != rrd1 || rval0 != rval1)));
```

### Triple Modular Redundancy (TMR): vote and repair

For each output bit `S`, the voted output `V` is

$$V = (S_0 \land S_1) \lor (S_1 \land S_2) \lor (S_0 \land S_2)$$

so a fault in one core does not reach the memory or the retirement port. Voting alone leaves that core out of
step, and a later fault in a second core would then have no majority. `rtl/mist_esr_repair.sv` therefore
repairs it at once:

1. All three cores halt at their next instruction boundary.
2. Every register (`x1` to `x31`, the trap registers, the counters and the `pc`) is read from the three cores,
   voted, and written back to all of them. The program and data memories are not used.
3. The three cores continue together.

| Signal | Meaning |
| :--- | :--- |
| `fault_corrected`, `fault_core` | A core disagreed and was outvoted; which one (two cycles later) |
| `repairing` | The cores are stopped for a repair |
| `core_failed` | A core needed a fourth repair without 1,024 good cycles in between: it stays outvoted, the other two are compared |
| `uncorrectable`, `fault_unc` | No majority (pulse, sticky) |

The state of the repair logic itself is kept three times and voted.

Limits:

- An upset in a register is repaired when it first changes an output, or by the periodic repair (parameter `SCRUB`,
  every 2^20 clock cycles by default). Two hidden upsets in different cores at the same time can exceed the design:
  most such cases are reported as uncorrectable, but not all, because two faulty cores can agree with each other.
- The voter, the comparators, the clock, the reset and the memories are single; the memories have no error correction.
- The cores are built with `SECURE=0` (Machine mode only). User mode and PMP state cannot be restored by a repair.
- The cores stand still for about 280 cycles in each repair, also in the periodic ones, so an interrupt can be served that much later.
- No safety certification (ISO 26262, IEC 61508, DO-254) has been done.

### Memory Map

| Address Range | Size | Access | Description |
| :--- | :---: | :---: | :--- |
| `0x0000_0000 – 0x0000_7FFF` | 32 KB | R | Instruction memory (readable as data) |
| `0x2000_0000` | 4 B | W | `tohost` simulation mailbox |
| `0x8000_0000 – 0x8000_7FFF` | 32 KB | R/W | Data memory |

The SoCs have no interrupt sources; the TMR core `rtl/mist_esr_tmr.sv` has interrupt inputs.

---

## Repository Layout

```
MIST-ESR/
├── rtl/
│   ├── mist_esr_soc.sv         Dual-Core Lockstep (DCLS) safety SoC
│   ├── mist_esr_tmr.sv         three cores, voter and repair, with the ports of one core
│   ├── mist_esr_repair.sv      repair controller
│   ├── mist_esr_tmr_soc.sv     the TMR core with memories
│   └── mist_esr_isa_soc.sv     lockstep SoC used for ISA evaluation
├── shared/                     MIST-ES core with atomics, and its cells
├── tb/                         testbenches (lockstep + SEU injection, TMR voting, ISA driver)
├── tests/                      expected results, random upset test (seu/)
├── fpga/                       benchmark SoC for the Arty A7-100T
├── verif/                      architecture tests and comparison with Spike on the TMR core
├── programs/                   assembly test builders
├── sw/                         firmware, binary-to-hex utilities, linker script
└── tools/                      toolchain scripts (bin2hex.py)
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
