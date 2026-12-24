#!/bin/bash
# uec_mac item 1 gate: Lean on every run of the 4 variants (715 each), depth 2: verdicts reused by exact key
# (beh/run/verdicts.json, copied from the old repo), seeded 5 % recheck, every dump with no stored verdict
# judged; depth 4 (dumps byte-identical to depth 2): exact-key reuse.
cd /home/chuck/uec_mac/mac_top_pack_unpack_pilot
module load lean; module load architect-formal; module load lean; module load verilator/5.046
ulimit -n 65536 2>/dev/null || true
K=card,random,sweep,cov,reset
for name in beh txbeh_rxrtl txrtl_rxbeh txrtl_rxrtl; do
  case $name in beh) tx=beh; rx=beh;; txbeh_rxrtl) tx=beh; rx=rtl;; txrtl_rxbeh) tx=rtl; rx=beh;; txrtl_rxrtl) tx=rtl; rx=rtl;; esac
  echo "=== $name depth 2 $(date -Iseconds)"
  python3 beh/tools/run_all.py --txpack $tx --rxunpack $rx --kinds $K --skip-stim --fresh --grass-slots 2 --grass-jobs 2 \
    --recheck 5 --recheck-seed 2026 --summary beh/run/summary_item1_$name 2>&1 | grep -vE "^\s*$" | tail -40
  echo "=== $name depth 4 $(date -Iseconds)"
  python3 beh/tools/run_all.py --txpack $tx --rxunpack $rx --kinds $K --skip-stim --fresh --grass-slots 2 --grass-jobs 2 \
    --rx-df-slot-depth 4 --summary beh/run/summary_item1_${name}_d4 2>&1 | grep -vE "^\s*$" | tail -40
done
echo ITEM1_JUDGE_DONE $(date -Iseconds)
