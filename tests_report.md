# MIST-ESR Verification & Test Report

Comprehensive report of dual-core lockstep error detection, Triple Modular Redundancy (TMR) fault correction, official Berkeley `riscv-tests` architectural compliance, and bare-metal benchmarks on the **MIST-ESR** (RV32IMC Safety-Critical Processor).

---

## 1. Test Summary Matrix

| Test Category | Command | Target / Suite | Verdict | Passing / Total |
| :--- | :--- | :--- | :---: | :---: |
| **Lockstep Clean Run** | `make sim` (`./build.sh sim`) | Clean dual-core lockstep execution | **PASS** | 1/1 |
| **Lockstep SEU Injection** | `make sim` (`./build.sh sim`) | Cycle 60 fault injection caught at cycle 61 | **PASS** | 1/1 (caught) |
| **TMR Clean Run** | `make sim` (`./build.sh sim`) | Clean 3-core majority voting execution | **PASS** | 1/1 |
| **TMR SEU Injection** | `make sim` (`./build.sh sim`) | Core 2 PC corruption masked by voter | **PASS** | 1/1 (masked) |
| **Official ISA Compliance** | `make isa` (`./run_isa.sh`) | Berkeley `riscv-tests` (`ui`, `um`, `uc`) on DCLS SoC | **PASS** | 51/51 |
| **Verilator Benchmarks** | `make bench` (`make -C bench all`) | Cycle-accurate CoreMark 1.0 & Dhrystone 2.1 | **PASS** | 2/2 (CRCs Valid) |
| **Full Regression** | `make test` (`./run_tests.sh`) | Full battery verification against `tests/expected.txt` | **PASS** | 2/2 suites |

---

## 2. Berkeley ISA Compliance Breakdown (51/51 PASS)

- **`rv32ui` (Base Integer):** 42/42 passing (including `fence_i` and misaligned access `ma_data`).
- **`rv32um` (Multiply / Divide):** 8/8 passing.
- **`rv32uc` (Compressed 16-bit):** 1/1 passing (`rvc`).

*Safety Note:* Every test in the official Berkeley suite was evaluated with the hardware lockstep comparator actively enabled; all 51 tests executed with **zero comparator divergence**.

All tests execute via cycle-accurate Verilator simulation.
