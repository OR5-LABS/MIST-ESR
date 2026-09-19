# Kavacha-FT

**Fault-tolerant lockstep SoC built from Kavacha cores**. Part of the OR5 Labs AstraV core family.

[![CI](https://github.com/OR5-LABS/kavacha-ft/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/kavacha-ft/actions/workflows/ci.yml)

> **Status: research prototype.** It builds and passes its own self-checking simulations and the official riscv-tests rv32ui/rv32um/rv32uc suites on the lockstep SoC (see [Test status](#test-status) and [ISA test results](#isa-test-results)). It has not been through riscv-arch-test (RISCOF) compliance testing, formal verification or silicon, and is not yet production-ready.

## Purpose

The family's safety core: redundant Kavacha cores detect (dual lockstep) or mask (triple modular redundancy) a fault in one core.

| | |
|---|---|
| ISA | RV32IMC + Zicsr (Kavacha) |
| Specialty | Lockstep and TMR for safety-critical use. |
| License | MIT |

## Microarchitecture

- Dual-core lockstep SoC: two identical cores run the same stream; a cycle-by-cycle comparator raises `lockstep_err` and a sticky `fault`.
- Only core 0 drives memory; core 1 is the checker.
- TMR SoC variant: fault injection into one core is masked and the program still passes.

## Build and test

Requirements: Icarus Verilog 12, Python 3, and a RISC-V GCC (needed by `run_isa.sh`; `build.sh` hand-assembles its smoke program and needs no compiler). Scripts look for `riscv-none-elf-gcc` on `PATH`, or in the directory given by `RISCV_TC`. On Ubuntu, `gcc-riscv64-unknown-elf` works once aliased to the `riscv-none-elf-` prefix (see `.github/workflows/ci.yml`).

```bash
./build.sh                 # lockstep + TMR simulations (clean and fault-injected)
./run_isa.sh               # official riscv-tests rv32ui/rv32um/rv32uc on the lockstep SoC
./run_tests.sh             # run every test and compare with tests/expected.txt
./run_tests.sh --baseline  # re-record the baseline after an intended change
```

`run_tests.sh` compares each script's exit code and PASS/FAIL verdict counts with the recorded baseline, because most testbenches end with `$finish` and exit 0 even on failure. Each script also checks its own runs: `build.sh` requires the exact verdict line of each of its four simulations and exits non-zero on any FAIL, TIMEOUT or missing verdict, and `run_isa.sh` exits non-zero if any ISA test fails or no test runs.

The two fault-injection runs are deliberate negative controls: a fault is forced into a redundant core and the run only passes if the hardware reacts as designed (lockstep *detects* the divergence, TMR *masks* it). A run that reached the end without noticing the injected fault is reported as a failure.

## Test status

Recorded in an Ubuntu 24.04 container (Icarus Verilog 12, GCC 13.2 for RISC-V) on 20 September 2026.

| Script | Exit | PASS lines | FAIL lines | Result |
|---|---|---|---|---|
| `build.sh` | 0 | 4 | 0 | Pass (baseline) |
| `run_isa.sh` | 0 | 51 | 0 | Pass (baseline) |

`build.sh`'s four verdicts are: lockstep clean run correct, lockstep injected fault detected, TMR clean run correct, TMR injected fault masked.

## ISA test results

`./run_isa.sh` builds the official [riscv-tests](https://github.com/riscv-software-src/riscv-tests) from `third_party/compliance/` and runs them on the dual-core lockstep SoC (`rtl/kavacha_ft_isa_soc.sv`, a lockstep pair with one unified RAM at `0x8000_0000` so the tests can link code and data together). A test counts as PASS only when it writes `tohost == 1` **and** the lockstep comparator never flagged a divergence.

| Suite | Passed | Failed | Skipped |
|---|---|---|---|
| rv32ui | 42 | 0 | 0 |
| rv32um | 8 | 0 | 0 |
| rv32uc | 1 | 0 | 0 |
| **Total** | **51** | **0** | **0** |

Every test in the three suites ran; none was skipped. This covers RV32I (including `fence_i` and the misaligned-access test `ma_data`), RV32M and RV32C; Zicsr is exercised by the test environment, which programs `mtvec` before each test.

## Known limitations

- Uses an AstraV-era Kavacha snapshot, not the current [OR5-LABS/kavacha](https://github.com/OR5-LABS/kavacha).
- No safety certification (ISO 26262, DO-254) has been attempted.
- The ISA suites above are the official riscv-tests, not riscv-arch-test (RISCOF); no RISCOF results, riscv-formal proofs, coverage data, FPGA timing closure or ASIC results are published yet.
- The ISA tests run on the lockstep SoC only. The TMR SoC is exercised by `build.sh`'s smoke program, not by the riscv-tests suites.
- Fault injection is a single forced PC corruption in one core, not a randomized or exhaustive fault campaign; no fault-coverage (diagnostic-coverage) figure is claimed.
- Only the user-level suites are run: machine-mode suites (rv32mi), atomics (rv32ua) and floating point are not part of the claimed RV32IMC + Zicsr ISA and are not run.

## Vendored dependencies

- Kavacha RTL (AstraV-era snapshot) is vendored in `shared/kavacha/rtl/`.
- Stateless datapath leaf cells from the AstraV-era Gandiva (ALU, multiply/divide, register file, immediate generator and related packages) are vendored in `shared/gandiva/rtl/`. They are an older snapshot and are **not** kept in sync with [OR5-LABS/gandiva](https://github.com/OR5-LABS/gandiva).
- The riscv-tests assembly sources used by `run_isa.sh` (`rv32ui`, `rv32um`, `rv32uc`, the `rv64*` files they include, and `macros/scalar/test_macros.h`) are vendored unmodified in `third_party/compliance/riscv-tests/` under their own [LICENSE](third_party/compliance/riscv-tests/LICENSE). The bare-metal environment that adapts them to this SoC (`third_party/compliance/env/riscv_test.h` and `link.ld`: entry point, `mtvec` trap handler, `tohost` at `0x2000_0000`, everything linked at `0x8000_0000`) is written for this repository and is MIT like the rest of it.

## Design notes

The original author notes are in [`docs/design-notes.md`](docs/design-notes.md). They have not been re-verified; where they disagree with this README, this README and the tests are authoritative.

## The AstraV family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](LICENSE).
