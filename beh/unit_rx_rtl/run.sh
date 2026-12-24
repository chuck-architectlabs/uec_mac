#!/bin/bash
# RX smoke test with the RTL rx_unpack (beh/unit_rx_rtl; "Ada message tx_pack timing and rx_unpack
# RTL.md" item B5; E11 word FIFO, "Ada message E11 Part B replacement.md" and its read correction):
# rtl/rx_unpack.sv with the
# behavioral mac_core_rx, the RX assumes and monitors (asm_rx, rxwd_chk, mon_internal) and the
# rx_unpack assertions (beh/sva/rx_unpack_sva.sv, bound at mac_top by beh/sva/binds_rxunpack_rtl.sv),
# TX side stubbed. One binary per build (SEG_W 16, 8, 4); every
# scenario on each.
#   beh/unit_rx_rtl/run.sh [seg_w ...]      (default: 16 8 4)
# Environment: TESTS (default "pm1 pm4i pm4c pm8 pmmix pm3u"), SEEDS (default "1 2"), HDRMIX_SEEDS
# (default "3": seeds run with +hdrmix: DA classes, length/type with LEN and oor, bad FCS), DROP_SEEDS
# (default "4": seeds run with +inject=drops, bad SFD, control frames and runts across a cycle edge,
# all dropped: E11 discards), DROPMIX_SEEDS (default "5": +dropmix, bad SFD drops as beh/unit_rx's),
# NRAND (random frames per port, default 150), OUT (default beh/unit_rx_rtl/out),
# DEFS (extra verilator defines), DEPTH (RX_DF_SLOT_DEPTH, 2 (default) or 4: +define+MAC_RX_DF_SLOT_DEPTH,
# logs and builds named _d4), RTL (default ../rtl/rx_unpack.sv), SVA, BINDS, TBDIR (relative to beh/).
# A run passes with "SMOKE PASS" (no tb, asm, core or ast failure) and no CHECK-FAIL line (the
# assertions' end-of-run checks print one from their final block).
set -u
cd "${BEHDIR:-$(dirname "$0")/..}"
if ! command -v verilator >/dev/null 2>&1; then
  module load verilator/5.046 2>/dev/null || true
fi
BUILDS="${*:-16 8 4}"
TESTS="${TESTS:-pm1 pm4i pm4c pm8 pmmix pm3u}"
SEEDS="${SEEDS:-1 2}"
HDRMIX_SEEDS="${HDRMIX_SEEDS-3}"
DROP_SEEDS="${DROP_SEEDS-4}"
DROPMIX_SEEDS="${DROPMIX_SEEDS-5}"
NRAND="${NRAND:-150}"
OUT="${OUT:-unit_rx_rtl/out}"
RTL="${RTL:-../rtl/rx_unpack.sv}"
DEPTH="${DEPTH:-2}"
DEFS="${DEFS:-} +define+MAC_RX_DF_SLOT_DEPTH=$DEPTH"
DSUF=""; [ "$DEPTH" != 2 ] && DSUF="_d$DEPTH"
SVA="${SVA:-sva/rx_unpack_sva.sv}"
BINDS="${BINDS:-sva/binds_rxunpack_rtl.sv}"
TBDIR="${TBDIR:-unit_rx_rtl}"
mkdir -p "$OUT"
SRC="mac_top_pkg.sv sva/chk_pkg.sv mac_core_rx.sv $RTL mac_core.sv mac_top.sv
     sva/asm_rx.sv sva/rxwd_chk.sv sva/mon_internal.sv sva/binds_rx.sv $SVA $BINDS
     $TBDIR/stubs_tx.sv $TBDIR/tb_rx.sv"
fail=0
for s in $BUILDS; do
  obj="$OUT/obj_s$s$DSUF"
  if ! verilator --binary --timing --assert -Wno-fatal -Wno-lint -Wno-style -O1 +define+MAC_SEG_W=$s $DEFS \
       --top-module tb_rx -Mdir "$obj" -o tb_rx $SRC > "$OUT/build_s$s$DSUF.log" 2>&1; then
    echo "BUILD FAIL SEG_W=$s (see $OUT/build_s$s.log)"; fail=1; continue
  fi
  for t in $TESTS; do
    for seed in $SEEDS $(for h in $HDRMIX_SEEDS; do echo "h$h"; done) $(for h in $DROP_SEEDS; do echo "d$h"; done) \
                $(for h in $DROPMIX_SEEDS; do echo "m$h"; done); do
      extra=""
      case "$t" in pm8|pmmix|pm3u) extra="+inv";; esac
      case "$seed" in
        h*) seed=${seed#h}; extra="$extra +hdrmix";;
        d*) seed=${seed#d}; extra="$extra +inject=drops +rxu_unbuilt_drop_ok";;
        m*) seed=${seed#m}; extra="$extra +dropmix +rxu_unbuilt_drop_ok";;
      esac
      log="$OUT/run_s${s}${DSUF}_${t}_${seed}.log"
      "$obj/tb_rx" +test=$t +seed=$seed +nrand=$NRAND $extra > "$log" 2>&1
      line=$(grep -E "^SMOKE (PASS|FAIL)" "$log" || echo "SMOKE FAIL SEG_W=$s test=$t seed=$seed (no verdict)")
      if grep -q "^CHECK-FAIL" "$log"; then
        case "$line" in *PASS*) line="SMOKE FAIL SEG_W=$s test=$t seed=$seed (CHECK-FAIL at the end of the run)";; esac
      fi
      echo "$line | $(grep -E '^tb_rx: [0-9]+ packets' "$log" | sed 's/^tb_rx: //')"
      grep -E "^(mac_core_rx: max|asm_rx:|rx_unpack_sva:|rxwd_chk:)" "$log" | sed "s/^/    /"
      grep -E "^tb_rx: latency" "$log" | sed 's/^/    /'
      grep -E "^CHECK-FAIL" "$log" | head -3 | sed 's/^/    /'
      case "$line" in *PASS*) ;; *) fail=1;; esac
    done
  done
done
exit $fail
