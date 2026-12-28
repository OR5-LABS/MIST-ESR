#!/usr/bin/env bash
# run.sh <spike source> <spike build> <work dir> <first seed> <seeds> <instructions per seed>
# The TMR core against Spike (linked as a library) with random programs and interrupts: memory that is always
# ready and random wait states, each without and with random upsets in two of the cores and the repair controller.
set -uo pipefail
S=$(realpath "$1") B=$(realpath "$2") W=$(mkdir -p "$3" && realpath "$3") a=$4 n=$5 N=$6; H=$(cd "$(dirname "$0")" && pwd); export OBJCACHE=; rc=0
for w in 0 1; do bash "$H/build.sh" "$S" "$B" "$W/wait$w" "-GSTALL=$w" || exit 1
  echo "== wait$w"; "$W/wait$w/sim" $a $n $N || rc=1
  echo "== wait$w, upsets"; SEU=1 SEU_GAP=${SEU_GAP:-1500} SEU_CORES=6 "$W/wait$w/sim" $a $n $N || rc=1
done; exit $rc
