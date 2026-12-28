#!/usr/bin/env bash
# run_seu.sh [runs] [minimum gap] [maximum gap]: random single-bit upsets in every register of the three
# TMR cores and of the repair controller; the program must run exactly as without upsets.
set -euo pipefail
cd "$(dirname "$0")"
K=shared/mist_es/rtl; O=build/seu; N=${1:-400} G0=${2:-1500} G1=${3:-4000}; J=${JOBS:-2}
CC=; for c in "${RISCV_TC:+$RISCV_TC/}riscv-none-elf-gcc" "${RISCV_TC:+$RISCV_TC/}riscv64-unknown-elf-gcc"; do command -v "$c" >/dev/null && { CC=$c; break; }; done
[ -n "$CC" ] || { echo "no RISC-V GCC found (set RISCV_TC)"; exit 1; }
mkdir -p $O; "$CC" -march=rv32ima_zicsr -mabi=ilp32 -nostdlib -Wl,-Ttext=0 -Wl,--no-relax -o $O/work.elf tests/seu/work.S
"${CC%gcc}objcopy" -O binary -j .text $O/work.elf $O/work.bin; python3 sw/bin2hex.py $O/work.bin $O/work.hex
L=; for m in pkg alu branch csr decode immgen muldiv pmp regfile regfile_ecc rvc; do L="$L $K/mist_es_$m.sv"; done
L="$L $K/mist_es_core.sv rtl/mist_esr_repair.sv rtl/mist_esr_tmr.sv rtl/mist_esr_tmr_soc.sv"
rc=0; O0=$O
for SCRUB in ${SCRUB:-0 5000}; do     # clock cycles between two repairs without a fault, 0 = none
echo "== SCRUB=$SCRUB"; O=$O0/scrub$SCRUB; mkdir -p $O
V="${VERILATOR:-verilator} --cc --public-flat-rw --noassert -O3 -fno-life -Wno-fatal -Wno-lint -I$K -Irtl --top mist_esr_tmr_soc -GSCRUB=$SCRUB --Mdir $O/obj"
$V $L > $O/verilator.log 2>&1 || { tail -20 $O/verilator.log; exit 1; }
python3 tests/seu/gen_targets.py $O/obj $L > $O/targets.log
$V --exe --build -j "$J" -CFLAGS "-O2 -std=c++17 -DSCRUB=$SCRUB" $L "$PWD/tests/seu/seu.cpp" -o seu > $O/build.log 2>&1 || { grep -m10 error $O/build.log; exit 1; }
pids=(); for j in $(seq 0 $((J-1))); do ./$O/obj/seu $O0/work.hex $((1000000*j+1)) $((N/J)) $G0 $G1 1500 > $O/part$j.log 2>&1 & pids+=($!); done
for p in "${pids[@]}"; do wait $p || rc=1; done; cat $O/part*.log
done; exit $rc
