#!/usr/bin/env bash
# run_isa.sh — build and run the OFFICIAL riscv-tests (rv32ui, rv32um, rv32uc)
# on the MIST-ESR dual-core LOCKSTEP SoC under Verilator. A test only counts as PASS when the
# program writes tohost==1 AND the lockstep comparator never flagged a
# divergence (see tb/tb_mist_esr_isa.sv).
#
#   ./run_isa.sh                 # rv32ui rv32um rv32uc
#   ./run_isa.sh rv32um          # a single suite
#
# Sources: third_party/compliance/riscv-tests (upstream, own LICENSE);
# environment (entry point, mtvec trap, tohost, link script):
# third_party/compliance/env.
# Exits non-zero on any failure, on a build error, or if no test ran.
set -uo pipefail
cd "$(dirname "$0")"

# toolchain auto-detection
if [ -z "${RISCV_GCC:-}" ]; then
  for cand in riscv64-unknown-elf-gcc riscv-none-elf-gcc riscv64-elf-gcc riscv32-unknown-elf-gcc; do
    if command -v "$cand" >/dev/null 2>&1; then
      RISCV_GCC="$cand"
      break
    fi
  done
fi
GCC="${RISCV_GCC:-riscv-none-elf-gcc}"
PREFIX="${GCC%gcc}"
OBJCOPY="${PREFIX}objcopy"
PYTHON="${PYTHON:-$(command -v python3 || command -v python)}"
VERILATOR="${VERILATOR:-verilator}"

G=shared/three_sipp_esr/rtl; K=shared/mist_es/rtl
CMP=third_party/compliance
DIRS="${*:-rv32ui rv32um rv32uc}"
BUILD=build/isa
mkdir -p "$BUILD" sim build/test-logs

# Tests that cannot run on this SoC, with the reason. They are reported as
# SKIP and are never silently dropped.
skip_reason() {
  case "$1" in
    *) echo "" ;;
  esac
}

echo "== Building the lockstep ISA simulation =="
if [ ! -x sim/Vtb_mist_esr_isa ] || [ "$G/three_sipp_esr_pkg.sv" -nt sim/Vtb_mist_esr_isa ] || [ "$K/mist_es_core.sv" -nt sim/Vtb_mist_esr_isa ] || [ rtl/mist_esr_isa_soc.sv -nt sim/Vtb_mist_esr_isa ] || [ tb/tb_mist_esr_isa.sv -nt sim/Vtb_mist_esr_isa ]; then
  if ! "$VERILATOR" --binary --timing -Wno-fatal -I"$G" -I"$K" -Irtl \
        "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
        "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_csr.sv" "$G/three_sipp_esr_rvc.sv" \
        "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_branch.sv" "$G/three_sipp_esr_decode.sv" \
        "$G/three_sipp_esr_pmp.sv" "$K/mist_es_core.sv" \
        rtl/mist_esr_isa_soc.sv tb/tb_mist_esr_isa.sv -o ../sim/Vtb_mist_esr_isa 2>"$BUILD/verilator.log"; then
    echo "ERROR: simulation build failed"; cat "$BUILD/verilator.log"; exit 1
  fi
fi

pass=0; fail=0; skip=0; failed=""; skipped=""
for d in $DIRS; do
  for src in $CMP/riscv-tests/isa/$d/*.S; do
    [ -f "$src" ] || continue
    t=$(basename "$src" .S)
    reason=$(skip_reason "$d/$t")
    if [ -n "$reason" ]; then
      printf "  %-18s SKIP (%s)\n" "$d/$t" "$reason"
      skip=$((skip+1)); skipped="$skipped $d/$t"; continue
    fi
    if ! $GCC -march=rv32imc_zicsr_zifencei -mabi=ilp32 -nostdlib -nostartfiles \
         -static -fno-pic -Wl,--no-relax -I $CMP/env \
         -I $CMP/riscv-tests/isa/macros/scalar -T $CMP/env/link.ld \
         "$src" -o "$BUILD/$t.elf" 2>"$BUILD/$t.cc.log"; then
      printf "  %-18s FAIL (build error, see %s)\n" "$d/$t" "$BUILD/$t.cc.log"
      fail=$((fail+1)); failed="$failed $d/$t(build)"; continue
    fi
    $OBJCOPY -O binary "$BUILD/$t.elf" "$BUILD/$t.bin"
    "$PYTHON" tools/bin2hex.py "$BUILD/$t.bin" "$BUILD/$t.hex" >/dev/null
    res=$(./sim/Vtb_mist_esr_isa +HEX="$(pwd)/$BUILD/$t.hex" 2>/dev/null | grep -a "RESULT:")
    if [ "$res" = "RESULT: PASS" ]; then
      printf "  %-18s PASS\n" "$d/$t"; pass=$((pass+1))
    else
      printf "  %-18s %s\n" "$d/$t" "${res:-RESULT: FAIL (no verdict)}"
      fail=$((fail+1)); failed="$failed $d/$t"
    fi
  done
done

echo "============================================================"
echo "riscv-tests on MIST-ESR lockstep: $pass passed, $fail failed, $skip skipped, of $((pass+fail+skip))"
[ -n "$skipped" ] && echo "SKIPPED:$skipped"
if [ -n "$failed" ]; then echo "FAILED:$failed"; exit 1; fi
if [ "$pass" -eq 0 ]; then echo "ERROR: no tests ran"; exit 1; fi
exit 0
