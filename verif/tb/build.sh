#!/usr/bin/env bash
# build.sh <repo root> <out dir on an executable file system> [extra verilator args]
set -euo pipefail
R=$(realpath "$1"); O=$2; shift 2; H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$O"; O=$(realpath "$O")
G=$R/shared/three_sipp_esr/rtl; F=$G/three_sipp_esr_pkg.sv; for m in alu branch csr decode immgen muldiv pmp regfile regfile_ecc rvc; do F="$F $G/three_sipp_esr_$m.sv"; done
F="$F $R/shared/mist_es/rtl/mist_es_core.sv $R/rtl/mist_esr_repair.sv $R/rtl/mist_esr_tmr.sv"
V="--cc --public-flat-rw -O3 -fno-life --assert --top vtop -Wno-fatal -Wno-lint -I$G --Mdir $O/obj"
verilator $V "$@" $F $H/vtop.sv > "$O/build.log" 2>&1 && python3 $R/tests/seu/gen_targets.py $O/obj $F > "$O/targets.log" &&
verilator $V --exe --build -j "${J:-1}" -CFLAGS "-O2 -std=c++17 -I$R/tests/seu" -o vtop "$@" $F $H/vtop.sv $H/vtop.cpp >> "$O/build.log" 2>&1 || { grep -m12 rror "$O/build.log"; exit 1; }
