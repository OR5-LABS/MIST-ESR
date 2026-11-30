#!/usr/bin/env bash
# Build & run MIST-ESR (dual-core lockstep + TMR) under Verilator: clean runs must PASS with
# no fault; the fault-injection runs are negative controls — lockstep must
# DETECT the divergence, TMR must MASK it and still finish correctly.
# Every run is checked against its expected verdict line, and the script exits
# non-zero if any run reports FAIL, TIMEOUT or no verdict at all.
# Usage: ./build.sh [sim|arch|arch-sim|clean]   (arch = riscv-arch-test suites)
set -euo pipefail
cd "$(dirname "$0")"
G=shared/three_sipp_esr/rtl; K=shared/mist_es/rtl
VERILATOR="${VERILATOR:-verilator}"
PYTHON="${PYTHON:-$(command -v python3 || command -v python)}"

if [[ "${1:-sim}" == "clean" ]]; then rm -rf sim programs/build *.vcd; echo Cleaned; exit 0; fi
mkdir -p sim programs/build build/run-logs

# ---- RISC-V architecture tests (riscv-arch-test 2.7.4) ---------------------
#   arch-sim  build the signature-dumping simulator (sim/tb_mist_esr_arch)
#   arch      build it, then run arch-test/run_arch_test.py (pass runner args
#             after the action, e.g. ./build.sh arch --suite M)
ACTION="${1:-sim}"
if [[ "$ACTION" == "arch-sim" || "$ACTION" == "arch" ]]; then
  echo "Building the architecture-test simulator..."
  verilator --binary --timing -j 2 -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC \
    --timescale 1ns/1ps --Mdir sim/arch_obj -o ../tb_mist_esr_arch -I"$G" -I"$K" -Irtl \
    "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_csr.sv" "$G/three_sipp_esr_rvc.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_branch.sv" "$G/three_sipp_esr_decode.sv" "$G/three_sipp_esr_pmp.sv" "$K/mist_es_core.sv" rtl/mist_esr_soc.sv tb/tb_mist_esr_arch.sv
  if [[ "$ACTION" == "arch" ]]; then
    shift
    exec "$PYTHON" arch-test/run_arch_test.py "$@"
  fi
  exit 0
fi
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

if [ ! -x sim/Vtb_mist_esr ] || [ "$G/three_sipp_esr_pkg.sv" -nt sim/Vtb_mist_esr ] || [ "$K/mist_es_core.sv" -nt sim/Vtb_mist_esr ] || [ rtl/mist_esr_soc.sv -nt sim/Vtb_mist_esr ] || [ tb/tb_mist_esr.sv -nt sim/Vtb_mist_esr ]; then
  "$VERILATOR" --binary --timing -Wno-fatal -I"$G" -I"$K" -Irtl \
    "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
    "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_csr.sv" "$G/three_sipp_esr_rvc.sv" \
    "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_branch.sv" "$G/three_sipp_esr_decode.sv" "$G/three_sipp_esr_pmp.sv" "$K/mist_es_core.sv" \
    rtl/mist_esr_soc.sv tb/tb_mist_esr.sv -o ../sim/Vtb_mist_esr > build/run-logs/build_lockstep.log 2>&1
fi

echo "== Lockstep clean run (expect a clean, correct result) =="
run lockstep-clean "[TB] PASS — result correct, lockstep clean" -- \
  ./sim/Vtb_mist_esr "+IMEM=$(pwd)/programs/build/smoke.hex"

echo "== Lockstep fault-injection run (expect the divergence to be detected) =="
run lockstep-inject "[TB] PASS — injected fault detected by the comparator" -- \
  ./sim/Vtb_mist_esr "+IMEM=$(pwd)/programs/build/smoke.hex" +INJECT=1

# ---- TMR (triple-modular redundancy: fault CORRECTION) --------------------
echo ""
if [ ! -x sim/Vtb_mist_esr_tmr ] || [ "$G/three_sipp_esr_pkg.sv" -nt sim/Vtb_mist_esr_tmr ] || [ "$K/mist_es_core.sv" -nt sim/Vtb_mist_esr_tmr ] || [ rtl/mist_esr_tmr_soc.sv -nt sim/Vtb_mist_esr_tmr ] || [ tb/tb_mist_esr_tmr.sv -nt sim/Vtb_mist_esr_tmr ]; then
  "$VERILATOR" --binary --timing --flatten -Wno-fatal -I"$G" -I"$K" -Irtl \
    "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
    "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_csr.sv" "$G/three_sipp_esr_rvc.sv" \
    "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_branch.sv" "$G/three_sipp_esr_decode.sv" "$G/three_sipp_esr_pmp.sv" "$K/mist_es_core.sv" \
    rtl/mist_esr_tmr_soc.sv tb/tb_mist_esr_tmr.sv -o ../sim/Vtb_mist_esr_tmr > build/run-logs/build_tmr.log 2>&1
fi

echo "== TMR clean run (expect a clean, correct result) =="
run tmr-clean "[TMR] CLEAN: PASS" -- \
  ./sim/Vtb_mist_esr_tmr "+IMEM=$(pwd)/programs/build/smoke.hex"

echo "== TMR fault-injection run (expect the fault to be corrected) =="
run tmr-inject "[TMR] INJECT: PASS (fault in core2 masked, result correct)" -- \
  ./sim/Vtb_mist_esr_tmr "+IMEM=$(pwd)/programs/build/smoke.hex" +INJECT=1

exit $rc
