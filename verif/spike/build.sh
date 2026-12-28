#!/usr/bin/env bash
# build.sh <spike source> <spike build> <work dir> "<verilator options>"
set -euo pipefail
S=$1 B=$2 W=$3 V=${4:-}; H=$(cd "$(dirname "$0")" && pwd); R=$(realpath "$H/../.."); mkdir -p "$W"; W=$(realpath "$W")
G=$R/shared/three_sipp_esr/rtl; F=$G/three_sipp_esr_pkg.sv; for m in alu branch csr decode immgen muldiv pmp regfile regfile_ecc rvc; do F="$F $G/three_sipp_esr_$m.sv"; done
F="$F $R/shared/mist_es/rtl/mist_es_core.sv $R/rtl/mist_esr_repair.sv $R/rtl/mist_esr_tmr.sv"
INC="-iquote $H -iquote $R/tests/seu -iquote $W -iquote $B -iquote $S -iquote $S/riscv -iquote $S/softfloat -iquote $S/fesvr -iquote $S/disasm"
V="--cc --public-flat-rw -O3 -fno-life --noassert --top dut -Wno-fatal -Wno-lint -I$G --Mdir $W $V"
verilator $V $F "$H/dut.sv" > "$W.log" 2>&1 && python3 $R/tests/seu/gen_targets.py $W $F >> "$W.log" &&
verilator $V --exe --build -j 1 -CFLAGS "-std=c++20 -O2 -w -fno-access-control $INC" \
  -LDFLAGS "$B/libriscv.a $B/libdisasm.a $B/libsoftfloat.a $B/libfesvr.a -ldl -lpthread" -o sim $F "$H/dut.sv" "$H/cosim.cpp" >> "$W.log" 2>&1 || { grep -m12 -E 'rror|undefined' "$W.log"; exit 1; }
