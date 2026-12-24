#!/bin/bash
# Regenerate pilotB-final's dumps (uec_mac item 0 reference), simulation only.
set -x
source /etc/profile.d/modules.sh
module load verilator/5.046
cd /home/chuck/pilotB_ref/mac_top_pack_unpack_pilot
python3 beh/tools/restore_stim.py || exit 1
python3 beh/tools/restore_stim.py --check || exit 1
K=card,random,sweep,cov,reset
for v in "beh beh" "beh rtl" "rtl beh" "rtl rtl"; do
  set -- $v
  name=$( [ "$1 $2" = "beh beh" ] && echo beh || echo tx$1_rx$2 )
  dd=$( [ $name = beh ] && echo beh/run/dump || echo beh/run/dump_$name )
  python3 beh/tools/run_all.py --txpack $1 --rxunpack $2 --kinds $K --skip-stim --no-judge --fresh \
     --summary beh/run/summary_ref_$name || echo "FAIL d2 $name"
  python3 beh/tools/run_all.py --txpack $1 --rxunpack $2 --kinds $K --skip-stim --rx-df-slot-depth 4 \
     --sim-compare --ref-dumps $dd || echo "FAIL d4 $name"
  python3 beh/tools/compare_dumps.py --part C --ref beh/run/dump_rel_$name --new $dd \
     --kinds run,sweep,cov,reset --cov-ref beh/run/dump_rel_$name --out beh/run/compare_ref_$name || echo "FAIL cmp $name"
done
echo REF_REGEN_DONE
