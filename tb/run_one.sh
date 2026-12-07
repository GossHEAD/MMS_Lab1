#!/usr/bin/env bash
# One test, one seed: tb/run_one.sh codec_reset_test 2026
# Log: build/uvm/run.log, waveform: build/uvm/wave.vcd
set -u
cd "$(dirname "$0")/.."
TEST=${1:?usage: tb/run_one.sh <test> [seed]}
SEED=${2:-2026}
make --no-print-directory uvm UVM_TEST="$TEST" SEED="$SEED" \
  UVM_FILES='rtl/Codec.sv tb/codec_if.sv tb/codec_pkg.sv tb/codec_tb_top.sv'
rc=$?
grep -E "\[(RESULT|SB)\]" build/uvm/run.log | tail -3
exit $rc
