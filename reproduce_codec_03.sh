#!/usr/bin/env bash
set -u
cd "$(dirname "$0")"
echo "CODEC-03: expected decoded byte=0x63, actual byte=0x62; UVM FAIL is the expected result."
mkdir -p results/repro
tb/run_one.sh codec_repro_decode_c_test 2026
rc=$?
cp build/uvm/run.log results/repro/CODEC-03.log
[ -f build/uvm/wave.vcd ] && cp build/uvm/wave.vcd results/repro/CODEC-03.vcd
echo "CODEC-03 evidence: results/repro/CODEC-03.log and CODEC-03.vcd"
exit "$rc"
