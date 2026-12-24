#!/bin/bash
# Lint and compile logs of the RTL rx_unpack ("Ada message tx_pack timing and rx_unpack RTL.md" B5.5; E11 word FIFO
# with the read correction). DEPTH=4 writes the RX_DF_SLOT_DEPTH 4 logs (_d4).
#   rtl/results/lint_rx_unpack_<build>.log    : verilator --lint-only -Wall on rtl/rx_unpack.sv with
#                                               beh/mac_top_pkg.sv, top rx_unpack
#   rtl/results/compile_rx_unpack_<build>.log : verilator --binary of the unit bench beh/unit_rx_rtl (RTL
#                                               rx_unpack, mac_core_rx, asm_rx, rxwd_chk, mon_internal,
#                                               the rx_unpack_sva bind)
# Each log starts with the command and the warning count; every remaining warning is listed with
# its reason in rtl/results/README_rx_unpack.md.
set -u
cd "$(dirname "$0")/../.."
module load verilator/5.046 2>/dev/null || true
OUT=rtl/results
DEPTH=${DEPTH:-2}                 # RX_DF_SLOT_DEPTH 2 (logs <build>.log) or 4 (logs <build>_d4.log)
DSUF=""; [ "$DEPTH" != 2 ] && DSUF="_d$DEPTH"
WORK=${WORK:-$(mktemp -d /tmp/rxunpack_compile.XXXX)}   # private build dirs
mkdir -p "$WORK"
for B in 16x2:16 8x4:8 4x6:4; do
  b=${B%%:*}; w=${B##*:}
  cmd="verilator --lint-only -Wall +define+MAC_SEG_W=$w +define+MAC_RX_DF_SLOT_DEPTH=$DEPTH beh/mac_top_pkg.sv rtl/rx_unpack.sv --top-module rx_unpack"
  log=$($cmd 2>&1)
  n=$(echo "$log" | grep -c '^%Warning')
  nr=$(echo "$log" | grep '^%Warning' | grep -vc 'beh/mac_top_pkg.sv')
  { echo "# Verilator 5.046 lint, build $b (SEG_W $w): $cmd"
    echo "# warnings: $n ($nr in rtl/rx_unpack.sv; the rest UNUSEDPARAM in the shared package, see rtl/results/README_rx_unpack.md)"
    echo "$log"; } > $OUT/lint_rx_unpack_$b$DSUF.log
  echo "lint $b: $n warnings, $nr in rtl/rx_unpack.sv"
  cmd="verilator --binary --timing --assert -O1 +define+MAC_SEG_W=$w +define+MAC_RX_DF_SLOT_DEPTH=$DEPTH mac_top_pkg.sv sva/chk_pkg.sv mac_core_rx.sv ../rtl/rx_unpack.sv mac_core.sv mac_top.sv sva/asm_rx.sv sva/rxwd_chk.sv sva/mon_internal.sv sva/binds_rx.sv sva/rx_unpack_sva.sv sva/binds_rxunpack_rtl.sv unit_rx_rtl/stubs_tx.sv unit_rx_rtl/tb_rx.sv --top-module tb_rx -Mdir $WORK/obj_$w$DSUF -o tb_rx"
  log=$(cd beh && $cmd 2>&1); rc=$?
  n=$(echo "$log" | grep -c '^%Warning')
  nr=$(echo "$log" | grep '^%Warning' | grep -c 'rtl/rx_unpack.sv')
  { echo "# Verilator 5.046 compile (unit bench beh/unit_rx_rtl with the RTL rx_unpack), build $b (SEG_W $w), run from beh/:"
    echo "# $cmd"
    echo "# warnings: $n ($nr in rtl/rx_unpack.sv); result: $([ $rc = 0 ] && echo 'binary built' || echo 'BUILD FAILED')"
    echo "$log" | grep -vE '^- V e r i l a t' ; } > $OUT/compile_rx_unpack_$b$DSUF.log
  echo "compile $b: rc=$rc, $n warnings ($nr in rtl/rx_unpack.sv)"
done
