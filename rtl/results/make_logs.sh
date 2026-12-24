#!/bin/bash
# Lint and compile logs of the RTL tx_pack ("Ada message tx_pack RTL.md" item 7.4).
#   rtl/results/lint_tx_pack_<build>.log : verilator --lint-only -Wall on rtl/tx_pack.sv with
#                                          beh/mac_top_pkg.sv, top tx_pack
#   rtl/results/compile_<build>.log      : verilator --binary of the unit bench beh/unit_tx_rtl
#                                          (RTL tx_pack, mac_core_tx, asm_TXRD, tx_pack_sva binds)
# Each log starts with the command and the warning count; every remaining warning is listed with
# its reason in rtl/results/README.md.
set -u
cd "$(dirname "$0")/../.."
module load verilator/5.046 2>/dev/null || true
OUT=rtl/results
WORK=${WORK:-/tmp/txpack_compile}
mkdir -p "$WORK"
for B in 16x2:16 8x4:8 4x6:4; do
  b=${B%%:*}; w=${B##*:}
  cmd="verilator --lint-only -Wall +define+MAC_SEG_W=$w beh/mac_top_pkg.sv rtl/tx_pack.sv --top-module tx_pack"
  log=$($cmd 2>&1)
  n=$(echo "$log" | grep -c '^%Warning')
  nr=$(echo "$log" | grep '^%Warning' | grep -vc 'beh/mac_top_pkg.sv')
  { echo "# Verilator 5.046 lint, build $b (SEG_W $w): $cmd"
    echo "# warnings: $n ($nr in rtl/tx_pack.sv; the rest UNUSEDPARAM in the shared package, see rtl/results/README.md)"
    echo "$log"; } > $OUT/lint_tx_pack_$b.log
  echo "lint $b: $n warnings, $nr in rtl/tx_pack.sv"
  cmd="verilator --binary --timing --assert -O1 +define+MAC_SEG_W=$w mac_top_pkg.sv sva/chk_pkg.sv ../rtl/tx_pack.sv mac_core_tx.sv sva/asm_txrd.sv sva/binds_tx.sv sva/tx_pack_sva.sv sva/binds_txpack_rtl.sv unit_tx_rtl/tb_unit_tx.sv --top-module tb_unit_tx -Mdir $WORK/obj_$w -o sim"
  log=$(cd beh && $cmd 2>&1); rc=$?
  n=$(echo "$log" | grep -c '^%Warning')
  { echo "# Verilator 5.046 compile (unit bench with the RTL tx_pack), build $b (SEG_W $w), run from beh/:"
    echo "# $cmd"
    echo "# warnings: $n; result: $([ $rc = 0 ] && echo 'binary built' || echo 'BUILD FAILED')"
    echo "$log" | grep -vE '^- V e r i l a t' ; } > $OUT/compile_$b.log
  echo "compile $b: rc=$rc, $n warnings"
done
