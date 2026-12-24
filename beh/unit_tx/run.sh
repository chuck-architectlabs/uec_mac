#!/bin/bash
# Smoke test of the behavioral TX path (tx_pack, mac_core_tx, asm_TXRD bind): lint, then build
# and run each SEG_W build on both port maps (pm 1: one 1.6T port; pm 2: 800G at 0 + 400G at 4).
# Usage: beh/unit_tx/run.sh [seeds...]   (default seeds 1 2 3; NRAND=<n> random packets per port)
# Lint: -Wall; the only warnings left are in shared files this agent does not own
# (mac_top_pkg.sv UNUSEDPARAM, chk_pkg.sv PROCASSINIT); they are filtered from the output.
set -u
cd "$(dirname "$0")/.."
module load verilator/5.046 2>/dev/null || true
SEEDS=${*:-1 2 3}
NRAND=${NRAND:-150}
SRC="mac_top_pkg.sv sva/chk_pkg.sv tx_pack.sv mac_core_tx.sv sva/asm_txrd.sv sva/binds_tx.sv"
rc=0
for W in 16 8 4; do
  echo "=== SEG_W=$W lint (-Wall)"
  L=$(verilator --lint-only -Wall +define+MAC_SEG_W=$W $SRC unit_tx/tb_unit_tx.sv --top-module tb_unit_tx --timing 2>&1 \
      | grep -E '^%Warning' | grep -vE 'mac_top_pkg.sv|chk_pkg.sv')
  if [ -n "$L" ]; then echo "$L"; rc=1; else echo "lint clean"; fi
  OBJ=unit_tx/obj_$W
  verilator --binary --timing --assert -Wno-fatal -O1 +define+MAC_SEG_W=$W $SRC unit_tx/tb_unit_tx.sv \
    --top-module tb_unit_tx -Mdir $OBJ -o sim >$OBJ.build.log 2>&1 || { echo "build failed, see $OBJ.build.log"; rc=1; continue; }
  for PM in 1 2; do
    for S in $SEEDS; do
      echo "--- SEG_W=$W pm=$PM seed=$S"
      OUT=$(./$OBJ/sim +pm=$PM +seed=$S +nrand=$NRAND | grep -vE '^- ')
      echo "$OUT" | grep -E '^(port|SEG_W|checks|RESULT)'
      echo "$OUT" | grep -E 'CHECK-FAIL|TB-ERROR' | head -5
      echo "$OUT" | grep -q 'RESULT: PASS' || rc=1
    done
  done
done
echo "overall: $([ $rc = 0 ] && echo PASS || echo FAIL)"
exit $rc
