#!/usr/bin/env bash
# Full regression: every test x every seed, one simulation per run, so one failure
# (or a hang that ends in UVM_FATAL) never stops the other experiments.
# Usage: tb/regress.sh                 # default seeds
#        SEEDS="2026 7 99" tb/regress.sh
#        TESTS="codec_reset_test" SEEDS=5 tb/regress.sh
set -u
cd "$(dirname "$0")/.."

FILES='rtl/Codec.sv tb/codec_if.sv tb/codec_pkg.sv tb/codec_tb_top.sv'
TESTS=${TESTS:-"codec_spec_example_test codec_enc_sizes_test codec_dec_sizes_test codec_edge_symbols_test codec_long_codes_test codec_backpressure_test codec_mem_latency_test codec_bases_test codec_repeat_test codec_reset_test codec_garbage_test codec_random_test codec_repro_bcnt_test codec_repro_encode_b_test codec_repro_decode_c_test"}
SEEDS=${SEEDS:-"2026 1 12345"}
OUT=results
mkdir -p "$OUT/logs" "$OUT/cov" "$OUT/waves"
SUMMARY="$OUT/summary.txt"
: > "$SUMMARY"

pass=0
fail=0
for t in $TESTS; do
  for s in $SEEDS; do
    tag="$t.$s"
    make --no-print-directory uvm UVM_TEST="$t" SEED="$s" UVM_FILES="$FILES" > "$OUT/logs/$tag.out" 2>&1
    rc=$?
    log=build/uvm/run.log
    if [ -f "$log" ]; then cp "$log" "$OUT/logs/$tag.log"; else cp "$OUT/logs/$tag.out" "$OUT/logs/$tag.log"; fi
    [ -f build/uvm/coverage.dat ] && cp build/uvm/coverage.dat "$OUT/cov/$tag.dat"
    if grep -q "^UVM_ERROR : *0$" "$OUT/logs/$tag.log" && grep -q "^UVM_FATAL : *0$" "$OUT/logs/$tag.log" && [ $rc -eq 0 ]; then
      res=PASS
      pass=$((pass + 1))
    else
      res=FAIL
      fail=$((fail + 1))
      [ -f build/uvm/wave.vcd ] && cp build/uvm/wave.vcd "$OUT/waves/$tag.vcd"
    fi
    ids=$(grep -oE '^UVM_(ERROR|FATAL) [^[]*\[[A-Za-z0-9_]+\]' "$OUT/logs/$tag.log" | grep -oE '\[[A-Za-z0-9_]+\]$' | sort | uniq -c | awk '{printf "%s%s x%s", sep, $2, $1; sep=", "}')
    line=$(printf "%-4s %-28s seed=%-8s make_rc=%-2s %s" "$res" "$t" "$s" "$rc" "$ids")
    echo "$line"
    echo "$line" >> "$SUMMARY"
  done
done

echo "TOTAL: pass=$pass fail=$fail" | tee -a "$SUMMARY"

VCOV=.tools/sources/verilator-5.052/bin/verilator_coverage
if [ -x "$VCOV" ] && ls "$OUT"/cov/*.dat > /dev/null 2>&1; then
  VERILATOR_ROOT=.tools/sources/verilator-5.052 "$VCOV" --write "$OUT/coverage_merged.dat" "$OUT"/cov/*.dat > /dev/null 2>&1 \
    && echo "merged coverage: $OUT/coverage_merged.dat" | tee -a "$SUMMARY"
fi
grep -h -A40 "\[COVERAGE\]" "$OUT"/logs/codec_random_test.*.log 2>/dev/null | head -60 > "$OUT/coverage_counters.txt"
[ $fail -eq 0 ]
