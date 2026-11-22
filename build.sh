#!/usr/bin/env bash
# Build & run Kavacha-FT (dual-core lockstep + TMR) under Verilator: clean runs must PASS with
# no fault; the fault-injection runs are negative controls — lockstep must
# DETECT the divergence, TMR must MASK it and still finish correctly.
# Every run is checked against its expected verdict line, and the script exits
# non-zero if any run reports FAIL, TIMEOUT or no verdict at all.
# Usage: ./build.sh [sim|clean]
set -euo pipefail
cd "$(dirname "$0")"
G=shared/gandiva/rtl; K=shared/kavacha/rtl
VERILATOR="${VERILATOR:-verilator}"
PYTHON="${PYTHON:-$(command -v python3 || command -v python)}"

if [[ "${1:-sim}" == "clean" ]]; then rm -rf sim programs/build *.vcd; echo Cleaned; exit 0; fi
mkdir -p sim programs/build build/run-logs
rc=0

# run <log> <expected-verdict-line> -- <command...>
run() {
  local log="build/run-logs/$1.log" want="$2"; shift 3
  "$@" 2>&1 | tee "$log"
  if ! grep -qaF "$want" "$log"; then
    echo "  ERROR: $log is missing the expected verdict: $want"; rc=1
  fi
  if grep -qaE '\b(FAIL|FAILED|TIMEOUT|MISMATCH)\b' "$log"; then
    echo "  ERROR: $log reports a failure"; rc=1
  fi
}

"$PYTHON" programs/build_smoke.py

if [ ! -x sim/Vtb_kavacha_ft ] || [ "$G/gandiva_pkg.sv" -nt sim/Vtb_kavacha_ft ] || [ "$K/kavacha_core.sv" -nt sim/Vtb_kavacha_ft ] || [ rtl/kavacha_ft_soc.sv -nt sim/Vtb_kavacha_ft ] || [ tb/tb_kavacha_ft.sv -nt sim/Vtb_kavacha_ft ]; then
  "$VERILATOR" --binary --timing -Wno-fatal -I"$G" -I"$K" -Irtl \
    "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
    "$G/gandiva_muldiv.sv" "$G/gandiva_csr.sv" "$G/gandiva_rvc.sv" \
    "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" "$G/gandiva_decode.sv" "$G/gandiva_pmp.sv" "$K/kavacha_core.sv" \
    rtl/kavacha_ft_soc.sv tb/tb_kavacha_ft.sv -o ../sim/Vtb_kavacha_ft > build/run-logs/build_lockstep.log 2>&1
fi

echo "== Lockstep clean run (expect a clean, correct result) =="
run lockstep-clean "[TB] PASS — result correct, lockstep clean" -- \
  ./sim/Vtb_kavacha_ft "+IMEM=$(pwd)/programs/build/smoke.hex"

echo "== Lockstep fault-injection run (expect the divergence to be detected) =="
run lockstep-inject "[TB] PASS — injected fault detected by the comparator" -- \
  ./sim/Vtb_kavacha_ft "+IMEM=$(pwd)/programs/build/smoke.hex" +INJECT=1

# ---- TMR (triple-modular redundancy: fault CORRECTION) --------------------
echo ""
if [ ! -x sim/Vtb_kavacha_ft_tmr ] || [ "$G/gandiva_pkg.sv" -nt sim/Vtb_kavacha_ft_tmr ] || [ "$K/kavacha_core.sv" -nt sim/Vtb_kavacha_ft_tmr ] || [ rtl/kavacha_ft_tmr_soc.sv -nt sim/Vtb_kavacha_ft_tmr ] || [ tb/tb_kavacha_ft_tmr.sv -nt sim/Vtb_kavacha_ft_tmr ]; then
  "$VERILATOR" --binary --timing -Wno-fatal -I"$G" -I"$K" -Irtl \
    "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
    "$G/gandiva_muldiv.sv" "$G/gandiva_csr.sv" "$G/gandiva_rvc.sv" \
    "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" "$G/gandiva_decode.sv" "$G/gandiva_pmp.sv" "$K/kavacha_core.sv" \
    rtl/kavacha_ft_tmr_soc.sv tb/tb_kavacha_ft_tmr.sv -o ../sim/Vtb_kavacha_ft_tmr > build/run-logs/build_tmr.log 2>&1
fi

echo "== TMR clean run (expect a clean, correct result) =="
run tmr-clean "[TMR] CLEAN: PASS" -- \
  ./sim/Vtb_kavacha_ft_tmr "+IMEM=$(pwd)/programs/build/smoke.hex"

echo "== TMR fault-injection run (expect the fault to be corrected) =="
run tmr-inject "[TMR] INJECT: PASS (fault in core2 masked, result correct)" -- \
  ./sim/Vtb_kavacha_ft_tmr "+IMEM=$(pwd)/programs/build/smoke.hex" +INJECT=1

exit $rc
