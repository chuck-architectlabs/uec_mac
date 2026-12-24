#!/bin/bash
# RX smoke test of the behavioral mac_top (beh/unit_rx). Builds one binary per
# build (SEG_W 16, 8, 4) and runs every scenario on each.
#   beh/unit_rx/run.sh [seg_w ...]      (default: 16 8 4)
# Environment: TESTS (default "pm1 pm4i pm4c pm8 pmmix pm3u"), SEEDS (default "1 2"),
# NRAND (random frames per port, default 150), EXTRA (plusargs, e.g. +dropmix), DEFS (extra
# defines, e.g. +define+MAC_RX_DF_SLOT_DEPTH=4), OUT (output directory, default unit_rx/out).
set -u
cd "$(dirname "$0")/.."
if ! command -v verilator >/dev/null 2>&1; then
  module load verilator/5.046 2>/dev/null || true
fi
BUILDS="${*:-16 8 4}"
TESTS="${TESTS:-pm1 pm4i pm4c pm8 pmmix pm3u}"
SEEDS="${SEEDS:-1 2}"
NRAND="${NRAND:-150}"
OUT="${OUT:-unit_rx/out}"
mkdir -p "$OUT"
SRC="mac_top_pkg.sv sva/chk_pkg.sv mac_core_rx.sv rx_unpack.sv mac_core.sv mac_top.sv
     sva/asm_rx.sv sva/rxwd_chk.sv sva/mon_internal.sv sva/binds_rx.sv unit_rx/stubs_tx.sv unit_rx/tb_rx.sv"
fail=0
for s in $BUILDS; do
  obj="$OUT/obj_s$s"
  if ! verilator --binary --timing --assert -Wno-fatal -Wno-lint -Wno-style +define+MAC_SEG_W=$s ${DEFS:-} \
       --top-module tb_rx -Mdir "$obj" -o tb_rx $SRC > "$OUT/build_s$s.log" 2>&1; then
    echo "BUILD FAIL SEG_W=$s (see $OUT/build_s$s.log)"; fail=1; continue
  fi
  for t in $TESTS; do
    for seed in $SEEDS; do
      extra=""
      case "$t" in pm8|pmmix|pm3u) extra="+inv";; esac
      extra="$extra ${EXTRA:-}"
      log="$OUT/run_s${s}_${t}_${seed}.log"
      "$obj/tb_rx" +test=$t +seed=$seed +nrand=$NRAND $extra > "$log" 2>&1
      line=$(grep -E "^SMOKE (PASS|FAIL)" "$log" || echo "SMOKE FAIL SEG_W=$s test=$t seed=$seed (no verdict)")
      echo "$line | $(grep -E '^tb_rx: [0-9]+ packets' "$log" | sed 's/^tb_rx: //')"
      grep -E "^(mac_core_rx: max|asm_rx:|rx_unpack:)" "$log" | sed "s/^/    /"
      grep -E "^tb_rx: latency" "$log" | sed 's/^/    /'
      case "$line" in *PASS*) ;; *) fail=1;; esac
    done
  done
done
exit $fail
