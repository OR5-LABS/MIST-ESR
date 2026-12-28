<p align="center"><a href="https://or5.org"><img src="assets/or5-logo.png" alt="OR5 Labs" width="120"></a></p>

# MIST-ESR

**Fault-tolerant SoCs built from MIST-ES cores**. Part of the OR5 Labs OR5 core family.

[![CI](https://github.com/OR5-LABS/mist-esr/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/mist-esr/actions/workflows/ci.yml)

> **Status: research prototype.** Test methods and results are in [tests.md](../tests.md). No safety certification has been attempted, and there is no silicon.

## Purpose

The family's safety core: redundant MIST-ES cores detect (dual lockstep) or mask and repair (triple modular redundancy) a fault in one core.

| | |
|---|---|
| ISA | RV32IMAC, Zicsr, Zifencei, Zicntr, Machine mode |
| Specialty | Lockstep and TMR for safety-critical use. |
| License | MIT |

## Microarchitecture

**Core.** `shared/mist_es/rtl/mist_es_core.sv` is the MIST-ES core with atomics. It runs one instruction at a time:
a fetch cycle and an execute cycle, more for loads, multiply, divide and atomics. The memories are read synchronously.
LR and SC take 4 and 3 cycles, the other atomics 6. `mcycle` stops while the core is halted.

**Dual lockstep.** Two cores run the same stream. Core 0 drives the memory. Requests, addresses, data and retired
instructions are compared in every cycle; a difference raises `lockstep_err` in that cycle and sets `fault`.
The cores are not stopped: reacting to `fault` is up to the system.

**Triple modular redundancy** (`rtl/mist_esr_tmr.sv`). All outputs of three cores go through a 2-of-3 vote, in the same
cycle. For a high clock each core reads its own copies of the memories, before the voter; a wrong address then reaches
one core only. Writes are always voted. The comparison behind it has two register stages, so that it does not limit the clock; a fault is masked at
once, and reported two cycles later.

**Repair** (`rtl/mist_esr_repair.sv`). The core that disagreed would stay out of step, and a second fault would
then have no majority. The repair logic uses the debug port of the cores: it halts all three at an instruction
boundary, reads each register from the three cores, votes, and writes the result to all of them, 6 cycles for each of
45 registers. The same repair also runs periodically without a fault. The cores then continue together. A core that does not halt is reset first. A core that needs a fourth
repair without 1,024 good cycles in between is given up (`core_failed`).

- The state of the repair logic and the copied value are kept three times and voted. Each core has its own control
  registers, so an upset there affects one core.
- `x0` is a real word of the register file memory. The repair writes it, with zero.
- Synthesis must not merge the copies: they are marked `dont_touch`.

## Build and test

See the [README](../README.md#build--test) for the tools and commands. `run_tests.sh` compares the exit code and the
number of PASS and FAIL lines of every script with `tests/expected.txt`.

## Known limitations

- A wrong bit stays unnoticed until it changes an output, or until the periodic repair (`SCRUB`, every 2^20 cycles by
  default) removes it. Two such bits in different cores at the same time can exceed the design. Usually this is
  reported (`uncorrectable`), because the three cores then disagree in three ways. It is not reported if two faulty
  cores agree with each other, for example if both take the same wrong branch. Random tests with one upset every 1,500
  to 3,000 cycles, far more than in any real environment, have shown this case.
- Voter, comparison, clock, reset and memories exist once; the memories have no error correction.
- Machine mode only: the repair cannot restore User mode and PMP state (`SECURE=1`).
- Inputs of the TMR core must be synchronous to its clock, or the cores see a change in different cycles.

## Vendored dependencies

- `shared/mist_es/rtl/` holds the MIST-ES core of [MIST-ES](https://github.com/OR5-LABS/MIST-ES), commit `e3702c9`, with atomics added.

## The OR5 family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](LICENSE).
