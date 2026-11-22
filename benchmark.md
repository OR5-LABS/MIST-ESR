# MIST-ESR Core Benchmark Report

Cycle-accurate performance and fault-tolerant verification of the **MIST-ESR** (RV32IMC Dual Lockstep & TMR Safety Core) in Verilator simulation.

---

## Executive Summary

| Benchmark | Workload | Status | Cycles | Score |
| :--- | :--- | :---: | :---: | :---: |
| **CoreMark 1.0** | 10 iterations | **PASS** | 7,787,290 | **1.2841 CoreMark/MHz** |
| **Dhrystone 2.1** | 1,000 runs | **PASS** | 1,216,073 | **0.467 DMIPS/MHz** (CPI = 2.471) |

---

## Detailed Performance Analysis

### 1. CoreMark 1.0

- **Compiler:** `riscv64-unknown-elf-gcc (13.2.0) -march=rv32imc_zicsr -mabi=ilp32 -O2`
- **Total Ticks:** 7,787,290 cycles across 10 iterations (778,729.0 cycles/iteration)
- **Validation:** All 4 validation checksums verified (`seedcrc=0xe9f5`, `crclist=0xe714`, `crcmatrix=0x1fd7`, `crcstate=0x8e3a`, `crcfinal=0xfcaf`).
- **Lockstep Verdict:** Dual cores executed 7.78 million cycles in lockstep with **zero comparator divergence**.
- **CoreMark / MHz:** **1.2841**

### 2. Dhrystone 2.1

- **Execution:** 1,000 runs, non-register variables.
- **Cycles:** 1,216,073 cycles for 492,031 instructions retired.
- **Cycles Per Instruction (CPI):** **2.471**
- **Dhrystones / Second / MHz:** **822**
- **DMIPS / MHz:** **0.467** (VAX-11/780 baseline of 1,757 Dhrystones/second).

---

## Safety & Fault-Tolerance Verification

- **Dual-Core Lockstep (DCLS):** Primary core (Core 0) and Checker core (Core 1) run in identical lockstep. Any mismatch on instruction fetch, memory load/store addresses, write data, byte enables, or instruction retirement immediately pulses `lockstep_err` and latches a sticky `fault`.
- **Fault Injection Validation:** Deliberate single-event upset (SEU) injection into Core 1's PC at cycle 60 is caught at cycle 61 (`fault=1`), proving the comparator is active and sensitive.
- **Triple Modular Redundancy (TMR):** In TMR mode, majority voting across 3 cores masks injected SEU errors automatically, ensuring zero software interruption.

---

## Reproduction Commands

```bash
# Build Verilator model and execute full benchmark suite
make bench

# Or run benchmarks individually
make coremark
make dhrystone
```
