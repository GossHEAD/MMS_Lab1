#!/usr/bin/env bash
set -u
cd "$(dirname "$0")"
echo "CODEC-01: expected bcnt=1, actual bcnt=0; UVM FAIL is the expected result."
mkdir -p results/repro
tb/run_one.sh codec_repro_bcnt_test 2026
rc=$?
cp build/uvm/run.log results/repro/CODEC-01.log
[ -f build/uvm/wave.vcd ] && cp build/uvm/wave.vcd results/repro/CODEC-01.vcd
echo "CODEC-01 evidence: results/repro/CODEC-01.log and CODEC-01.vcd"
exit "$rc"
