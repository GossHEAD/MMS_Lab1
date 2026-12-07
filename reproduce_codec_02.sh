#!/usr/bin/env bash
set -u
cd "$(dirname "$0")"
echo "CODEC-02: expected data=0x8000000000000000, actual data=0; UVM FAIL is the expected result."
mkdir -p results/repro
tb/run_one.sh codec_repro_encode_b_test 2026
rc=$?
cp build/uvm/run.log results/repro/CODEC-02.log
[ -f build/uvm/wave.vcd ] && cp build/uvm/wave.vcd results/repro/CODEC-02.vcd
echo "CODEC-02 evidence: results/repro/CODEC-02.log and CODEC-02.vcd"
exit "$rc"
