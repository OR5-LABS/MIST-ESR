#!/usr/bin/env bash
# run_isa.sh — build and run the OFFICIAL riscv-tests (rv32ui, rv32um, rv32uc)
# on the Kavacha-FT dual-core LOCKSTEP SoC. A test only counts as PASS when the
# program writes tohost==1 AND the lockstep comparator never flagged a
# divergence (see tb/tb_kavacha_ft_isa.sv).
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

TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="${GCC:-$TC/riscv-none-elf-gcc}"; OBJCOPY="${OBJCOPY:-$TC/riscv-none-elf-objcopy}"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl; K=shared/kavacha/rtl
CMP=third_party/compliance
DIRS="${*:-rv32ui rv32um rv32uc}"
BUILD=build/isa
mkdir -p "$BUILD" sim

# Tests that cannot run on this SoC, with the reason. They are reported as
# SKIP and are never silently dropped.
skip_reason() {
  case "$1" in
    *) echo "" ;;
  esac
}

echo "== Building the lockstep ISA simulation =="
if ! $IVL -g2012 -I "$G" -I "$K" -I rtl -o sim/tb_kavacha_ft_isa \
      "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
      "$G/gandiva_muldiv.sv" "$G/gandiva_csr.sv" "$G/gandiva_rvc.sv" \
      "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" "$G/gandiva_decode.sv" \
      "$G/gandiva_pmp.sv" "$K/kavacha_core.sv" \
      rtl/kavacha_ft_isa_soc.sv tb/tb_kavacha_ft_isa.sv 2>"$BUILD/iverilog.log"; then
  echo "ERROR: simulation build failed"; cat "$BUILD/iverilog.log"; exit 1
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
    python3 tools/bin2hex.py "$BUILD/$t.bin" "$BUILD/$t.hex" >/dev/null
    res=$($VVP sim/tb_kavacha_ft_isa +HEX="$BUILD/$t.hex" 2>/dev/null | grep -a "RESULT:")
    if [ "$res" = "RESULT: PASS" ]; then
      printf "  %-18s PASS\n" "$d/$t"; pass=$((pass+1))
    else
      printf "  %-18s %s\n" "$d/$t" "${res:-RESULT: FAIL (no verdict)}"
      fail=$((fail+1)); failed="$failed $d/$t"
    fi
  done
done

echo "============================================================"
echo "riscv-tests on Kavacha-FT lockstep: $pass passed, $fail failed, $skip skipped, of $((pass+fail+skip))"
[ -n "$skipped" ] && echo "SKIPPED:$skipped"
if [ -n "$failed" ]; then echo "FAILED:$failed"; exit 1; fi
if [ "$pass" -eq 0 ]; then echo "ERROR: no tests ran"; exit 1; fi
exit 0
