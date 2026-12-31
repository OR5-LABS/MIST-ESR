# MIST-ESR

**Fault-tolerant SoCs built from MIST-ES cores**. Part of the OR5 Labs OR5 core family.

[![CI](https://github.com/OR5-LABS/MIST-ESR/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/MIST-ESR/actions/workflows/ci.yml)

Test methods and results are in [tests.md](../tests.md).

## Purpose

The family's fault-tolerant core: redundant MIST-ES cores detect (dual lockstep) or mask and repair (triple modular redundancy) a fault in one core.

| | |
|---|---|
| ISA | RV32IMAC, Zicsr, Zifencei, counters `cycle` and `instret`, Machine mode |
| Specialty | Fault detection by lockstep; fault masking and repair by TMR. |
| License | MIT |

## Microarchitecture

**Core.** `shared/mist_es/rtl/mist_es_core.sv` is the MIST-ES core with atomics. It runs one instruction at a time:
a fetch cycle and an execute cycle, more for loads, multiply, divide and atomics. The memories are read synchronously.
LR and SC take 4 and 3 cycles, the other atomics 6. `mcycle` stops while the core is halted.

**Dual lockstep.** Two cores run the same stream. Core 0 drives the memory. Requests, addresses, data and retired
instructions are compared in every cycle; a difference raises `lockstep_err` in that cycle and sets `fault`. Addresses, data and results
count only while they are used:

```verilog
wire req0 = d_re0 | d_we0;
assign lockstep_err = !rst && (
    (i_en0 != i_en1) || (d_re0 != d_re1) || (d_we0 != d_we1) || (rv0 != rv1) ||
    (i_en0 && i_addr0 != i_addr1) || (req0 && (d_addr0 != d_addr1 || d_be0 != d_be1)) || (d_we0 && d_wdata0 != d_wdata1) ||
    (rv0 && (rpc0 != rpc1 || rin0 != rin1 || rwe0 != rwe1)) || (rv0 && rwe0 && (rrd0 != rrd1 || rval0 != rval1)));
```

The cores run on; the system reacts to `fault`.

**Triple modular redundancy** (`rtl/mist_esr_tmr.sv`). The memory and retirement outputs of three cores go through a 2-of-3 vote, in the same
cycle. For a high clock each core reads its own copies of the memories, before the voter; a wrong address then reaches
one core only. Writes are always voted. The comparison behind it has two register stages for a high clock; a fault is masked at
once, and reported two cycles later.

For each output bit `S` of the cores 0 to 2 the voted output is

$$V = (S_0 \land S_1) \lor (S_1 \land S_2) \lor (S_0 \land S_2)$$

**Repair** (`rtl/mist_esr_repair.sv`). The core that disagreed would stay out of step, and a second fault would
then have no majority. The repair logic uses the debug port of the cores: it halts all three at an instruction
boundary, reads each register from the three cores, votes, and writes the result to all of them, 6 cycles for each of
45 registers. The same repair also runs periodically without a fault. The cores then continue together. A core that does not halt is reset first. A core that needs a fourth
repair without 1,024 good cycles in between is given up (`core_failed`): the repairs end, and a
difference between the other two is reported as `uncorrectable`.

- The state of the repair logic and the copied value are kept three times and voted. Each core has its own control
  registers, so an upset there affects one core.
- Reports: `fault_corrected` and `fault_core` two cycles after the fault, `repairing` while the cores are stopped, `core_failed`, and
  `uncorrectable` with its sticky copy `fault_unc`.
- The registers are `x1` to `x31`, `mstatus`, `mie`, `mtvec`, `mscratch`, `mepc`, `mcause`, `mtval`, the counters, `dcsr` and the `pc`. The program and data
  memories stay as they are. The cores stand still for about 280 cycles; a pending interrupt is served after the repair.
- `x0` is a real word of the register file memory. The repair writes it, with zero.
- Synthesis must not merge the copies: the cores are marked `keep_hierarchy` (TMR) or `dont_touch` (lockstep), the
  registers of the repair logic `dont_touch`.
- A wrong bit is removed when it changes an output, or by the periodic repair (`SCRUB`, every 2^20 cycles by default). If the three
  cores disagree in three ways, `uncorrectable` reports it.
- The repair covers the registers of the Machine-mode core (`SECURE=0`).
- Inputs of the TMR core are synchronous to its clock, so that all cores see a change in the same cycle.

## Build and test

See the [README](../README.md#build-and-test) for the tools and commands. `run_tests.sh` compares the exit code and the
number of PASS and FAIL lines of every script with `tests/expected.txt`.

## Vendored dependencies

- `shared/mist_es/rtl/` holds the MIST-ES core of [MIST-ES](https://github.com/OR5-LABS/MIST-ES), commit `e3702c9`, with atomics added.

## The OR5 family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](../LICENSE).
