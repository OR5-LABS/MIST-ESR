<p align="center"><a href="https://or5.org"><img src="assets/or5-logo.png" alt="OR5 Labs" width="120"></a></p>

# MIST-ESR

**Fault-tolerant lockstep SoC built from MIST-ES cores**. Part of the OR5 Labs OR5 core family.

[![CI](https://github.com/OR5-LABS/mist-esr/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/mist-esr/actions/workflows/ci.yml)

> **Status: research prototype.** It builds and passes its own self-checking simulations (see [Test status](#test-status)). It has not been through architectural compliance testing, formal verification or silicon, and is not yet production-ready.

## Purpose

The family's safety core: redundant MIST-ES cores detect (dual lockstep) or mask (triple modular redundancy) a fault in one core.

| | |
|---|---|
| ISA | RV32IMC (MIST-ES) |
| Specialty | Lockstep and TMR for safety-critical use. |
| License | MIT |

## Microarchitecture

- Dual-core lockstep SoC: two identical cores run the same stream; a cycle-by-cycle comparator raises `lockstep_err` and a sticky `fault`.
- Only core 0 drives memory; core 1 is the checker.
- TMR SoC variant: fault injection into one core is masked and the program still passes.

## Build and test

Requirements: Icarus Verilog 12, Python 3 (with `numpy` for the FPU vectors), and a RISC-V GCC. Scripts look for `riscv-none-elf-gcc` on `PATH`, or in the directory given by `RISCV_TC`. On Ubuntu, `gcc-riscv64-unknown-elf` works once aliased to the `riscv-none-elf-` prefix (see `.github/workflows/ci.yml`).

```bash
./run_tests.sh             # run every test and compare with tests/expected.txt
./run_tests.sh --baseline  # re-record the baseline after an intended change
```

`run_tests.sh` compares each script's exit code and PASS/FAIL verdict counts with the recorded baseline, because most testbenches end with `$finish` and exit 0 even on failure. Some tests include deliberate negative controls, so a baseline can contain expected FAIL lines.

## Test status

Recorded in an Ubuntu 24.04 container (Icarus Verilog 12, GCC 13.2 for RISC-V) on 19 September 2026.

| Script | Exit | PASS lines | FAIL lines | Result |
|---|---|---|---|---|
| `build.sh` | 0 | 6 | 1 | Pass (baseline) |

## Known limitations

- Uses an OR5-era MIST-ES snapshot, not the current [OR5-LABS/mist_es](https://github.com/OR5-LABS/mist_es).
- No safety certification (ISO 26262, DO-254) has been attempted.
- riscv-arch-test v2.7.4 results are in `tests.md` (run `./build.sh arch`). No riscv-formal proofs, coverage data or ASIC results are published yet.

## Vendored dependencies

- MIST-ES RTL (OR5-era snapshot) is vendored in `shared/mist_es/rtl/`.
- Stateless datapath leaf cells from the OR5-era Three-SIPP-ESR (ALU, multiply/divide, register file, immediate generator and related packages) are vendored in `shared/three_sipp_esr/rtl/`. They are an older snapshot and are **not** kept in sync with [OR5-LABS/three_sipp_esr](https://github.com/OR5-LABS/three_sipp_esr).

## The OR5 family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](LICENSE).
