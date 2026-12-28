# Verification of MIST-ESR against reference models

Runs the RISC-V Architectural Certification Tests and random programs on the TMR core (`rtl/mist_esr_tmr.sv`) in
simulation. The architecture tests check themselves; their expected values come from the Sail reference model. They are
directed tests, not a full verification. Results are in `results/`, with the commit they belong to.

| Path | Purpose |
|---|---|
| `tb/` | The TMR core with a 16 MB RAM and test devices, an ELF loader and an instruction trace |
| `act/mkconfig.py` | Describes the core to the test suite: the list of its architectural choices |
| `act/run.sh` | Runs every compiled test and counts the results |
| `spike/` | Random programs on the core and on Spike, compared after every instruction |

The suite itself is not copied here. Needed: riscv-arch-test
`ff048d2af0f435591255c37d2cd07a2f4b2b7c26` with its Python packages in an active virtual
environment, the Sail RISC-V model 0.17.1, GCC 15 and Verilator. `$W` is a work directory on a
file system that can execute files, `$ACT` the riscv-arch-test checkout.

```bash
verif/tb/build.sh . $W/vt                        # -GSCRUB=10000 after it: periodic repair every 10,000 cycles
python3 verif/act/mkconfig.py $ACT $W/cfg 0 <gcc prefix> <sail_riscv_sim>
(cd $ACT && CONFIG_FILES=$W/cfg/test_config.yaml WORKDIR=$W/actwork make)
verif/act/run.sh $W/vt/obj/vtop $W/actwork/mist-esr/elfs $W/results
```

Random upsets, for the architecture tests and for Spike: `SEU=<seed>` switches them on, `SEU_GAP` is the smallest
distance in clock cycles, `SEU_CORES` a mask of the cores (`tests/seu/inject.h`). A test that ends with a double fault
which the core reported counts as `REPORTED`.

Comparison with Spike (`7d673bdd2582a39e39d128167c80d0e068124f5d`, built as static libraries):

```bash
verif/spike/run.sh $SPIKE $SPIKE/build $W/spike 1000 200 10000
```
