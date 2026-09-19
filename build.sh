#!/usr/bin/env bash
# Build & run Kavacha-FT (dual-core lockstep + TMR): clean runs must PASS with
# no fault; the fault-injection runs are negative controls — lockstep must
# DETECT the divergence, TMR must MASK it and still finish correctly.
# Every run is checked against its expected verdict line, and the script exits
# non-zero if any run reports FAIL, TIMEOUT or no verdict at all.
# Usage: ./build.sh [sim|clean]
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"; G=shared/gandiva/rtl; K=shared/kavacha/rtl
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

python programs/build_smoke.py
"$IVL" -g2012 -I "$G" -I "$K" -I rtl -o sim/tb_kavacha_ft \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_csr.sv" "$G/gandiva_rvc.sv" \
  "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" "$G/gandiva_decode.sv" "$G/gandiva_pmp.sv" "$K/kavacha_core.sv" \
  rtl/kavacha_ft_soc.sv tb/tb_kavacha_ft.sv
echo "== Lockstep clean run (expect a clean, correct result) =="
run lockstep-clean "[TB] PASS — result correct, lockstep clean" -- \
  "$VVP" sim/tb_kavacha_ft +IMEM=programs/build/smoke.hex
echo "== Lockstep fault-injection run (expect the divergence to be detected) =="
run lockstep-inject "[TB] PASS — injected fault detected by the comparator" -- \
  "$VVP" sim/tb_kavacha_ft +IMEM=programs/build/smoke.hex +INJECT=1

# ---- TMR (triple-modular redundancy: fault CORRECTION) --------------------
echo ""
"$IVL" -g2012 -I "$G" -I "$K" -I rtl -o sim/tb_kavacha_ft_tmr \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_csr.sv" "$G/gandiva_rvc.sv" \
  "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" "$G/gandiva_decode.sv" "$G/gandiva_pmp.sv" "$K/kavacha_core.sv" \
  rtl/kavacha_ft_tmr_soc.sv tb/tb_kavacha_ft_tmr.sv
echo "== TMR clean run (expect a clean, correct result) =="
run tmr-clean "[TMR] CLEAN: PASS" -- \
  "$VVP" sim/tb_kavacha_ft_tmr +IMEM=programs/build/smoke.hex
echo "== TMR fault-injection run (expect the fault to be corrected) =="
run tmr-inject "[TMR] INJECT: PASS (fault in core2 masked, result correct)" -- \
  "$VVP" sim/tb_kavacha_ft_tmr +IMEM=programs/build/smoke.hex +INJECT=1

exit $rc
