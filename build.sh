#!/usr/bin/env bash
# Build & run Kavacha-FT (dual-core lockstep): clean run must PASS with no
# fault; fault-injection run must DETECT the divergence. Usage: ./build.sh [sim|clean]
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"; G=shared/gandiva/rtl; K=shared/kavacha/rtl
if [[ "${1:-sim}" == "clean" ]]; then rm -rf sim programs/build *.vcd; echo Cleaned; exit 0; fi
mkdir -p sim programs/build
python programs/build_smoke.py
"$IVL" -g2012 -I "$G" -I "$K" -I rtl -o sim/tb_kavacha_ft \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_csr.sv" "$G/gandiva_rvc.sv" \
  "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" "$G/gandiva_decode.sv" "$G/gandiva_pmp.sv" "$K/kavacha_core.sv" \
  rtl/kavacha_ft_soc.sv tb/tb_kavacha_ft.sv
echo "== Lockstep clean run (expect PASS, no fault) =="
"$VVP" sim/tb_kavacha_ft +IMEM=programs/build/smoke.hex
echo "== Fault-injection run (expect divergence DETECTED) =="
"$VVP" sim/tb_kavacha_ft +IMEM=programs/build/smoke.hex +INJECT=1

# ---- TMR (triple-modular redundancy: fault CORRECTION) --------------------
echo ""
"$IVL" -g2012 -I "$G" -I "$K" -I rtl -o sim/tb_kavacha_ft_tmr \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_csr.sv" "$G/gandiva_rvc.sv" \
  "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" "$G/gandiva_decode.sv" "$G/gandiva_pmp.sv" "$K/kavacha_core.sv" \
  rtl/kavacha_ft_tmr_soc.sv tb/tb_kavacha_ft_tmr.sv
echo "== TMR clean run (expect PASS, no fault) =="
"$VVP" sim/tb_kavacha_ft_tmr +IMEM=programs/build/smoke.hex
echo "== TMR fault-injection run (expect fault CORRECTED, still PASS) =="
"$VVP" sim/tb_kavacha_ft_tmr +IMEM=programs/build/smoke.hex +INJECT=1
