#!/usr/bin/env bash
# run_rvfi.sh — build & run the MIST-ESR RVFI self-checking testbench under Verilator.
# Compiles mist_es_core with -DRISCV_FORMAL so its RVFI retirement port exists, runs the
# smoke program and checks the RVFI invariants on both lockstep cores.
#   ./run_rvfi.sh        # positive: expect "RVFI: PASS"
#   ./run_rvfi.sh neg    # negative control: expect "RVFI: FAIL"
set -euo pipefail
cd "$(dirname "$0")"

VERILATOR="${VERILATOR:-verilator}"
G=shared/three_sipp_esr/rtl
K=shared/mist_es/rtl
PYTHON="${PYTHON:-$(command -v python3 || command -v python)}"
mkdir -p sim build/run-logs programs/build
"$PYTHON" programs/build_smoke.py

echo "Building MIST-ESR RVFI testbench (-DRISCV_FORMAL)..."
"$VERILATOR" --binary --timing -j 2 -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC \
  -DRISCV_FORMAL --timescale 1ns/1ps --top-module tb_mist_esr_rvfi \
  --Mdir sim/rvfi_obj -o ../tb_mist_esr_rvfi -I"$G" -I"$K" -Irtl \
  "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
  "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_csr.sv" "$G/three_sipp_esr_rvc.sv" \
  "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_branch.sv" "$G/three_sipp_esr_decode.sv" \
  "$G/three_sipp_esr_pmp.sv" "$K/mist_es_core.sv" rtl/mist_esr_soc.sv tb/tb_mist_esr_rvfi.sv \
  > build/run-logs/rvfi.build.log 2>&1 || { tail -30 build/run-logs/rvfi.build.log; echo "ERROR: build failed"; exit 1; }

LOG=build/run-logs/rvfi.sim.log
NEG=""
if [[ "${1:-}" == "neg" ]]; then
  NEG="+NEG=1"; echo "== NEGATIVE CONTROL (expect RVFI: FAIL) =="
  want='^RVFI: FAIL'; bad='^RVFI: PASS'
else
  echo "== RVFI self-check (expect RVFI: PASS) =="
  want='^RVFI: PASS'; bad='^RVFI: FAIL'
fi

set +e
./sim/tb_mist_esr_rvfi "+IMEM=$(pwd)/programs/build/smoke.hex" $NEG > "$LOG" 2>&1; rc=$?
set -e
cat "$LOG"
if [ "$rc" -ne 0 ]; then echo "ERROR: simulator exited $rc"; exit 1; fi
if ! grep -qE "$want" "$LOG"; then echo "ERROR: expected verdict /$want/ not found"; exit 1; fi
if grep -qE "$bad" "$LOG"; then echo "ERROR: run reported a verdict matching /$bad/"; exit 1; fi
