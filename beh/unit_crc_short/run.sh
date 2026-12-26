#!/bin/bash
# Pilot A CRC engine on short frames (beh/unit_crc_short/README.md).
#   bash beh/unit_crc_short/run.sh [TAG]
# Environment: CRC_REPO (default /home/chuck/eth_mac_crc_pilot), CRC_REV (default 79ec255), SEEDS (default
# "1 2 3"), CYCLES (default 20000), OUT (default beh/unit_crc_short/out/<TAG>), TAG (default CRC_REV).
# The RTL is taken read-only from the Pilot A repository with `git archive CRC_REV src/rtl` into OUT and
# not changed; its file list is the repository's Bender.yml at that revision.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
CRC_REPO=${CRC_REPO:-/home/chuck/eth_mac_crc_pilot}
CRC_REV=${CRC_REV:-79ec255}
TAG=${1:-${TAG:-$CRC_REV}}
SEEDS=${SEEDS:-"1 2 3"}
CYCLES=${CYCLES:-20000}
OUT=${OUT:-$HERE/out/$TAG}
command -v verilator >/dev/null 2>&1 || module load verilator/5.046 2>/dev/null
mkdir -p "$OUT/rtl" "$OUT/stim" "$OUT/sim" "$OUT/rep"
git -C "$CRC_REPO" archive "$CRC_REV" src/rtl Bender.yml | tar -x -C "$OUT/rtl"
FILES=$(sed -n 's|^ *- \(src/rtl/[a-z0-9_]*\.sv\)$|\1|p' "$OUT/rtl/Bender.yml" | sed "s|^|$OUT/rtl/|")
{ echo "repo $CRC_REPO rev $(git -C "$CRC_REPO" rev-parse "$CRC_REV")"
  for f in $FILES; do echo "$(sha256sum "$f" | cut -c1-16) ${f#$OUT/rtl/}"; done; } > "$OUT/rtl_version.txt"
cat "$OUT/rtl_version.txt"
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -O2 --top-module tb_crc -Mdir "$OUT/obj" -o tb_crc \
  $FILES "$HERE/tb_crc.sv" > "$OUT/build.log" 2>&1 || { echo "BUILD FAIL ($OUT/build.log)"; exit 2; }
run() {   # name, gen args
  local name=$1; shift
  python3 "$HERE/crc_short.py" gen --out "$OUT/stim/$name" "$@" > "$OUT/stim/$name.gen.log" || return 1
  "$OUT/obj/tb_crc" +stim="$OUT/stim/$name.txt" +out="$OUT/sim/$name.out" > "$OUT/sim/$name.log" 2>&1 || return 1
  python3 "$HERE/crc_short.py" check --stim "$OUT/stim/$name" --out "$OUT/sim/$name.out" --report "$OUT/rep/$name.json"
  rm -f "$OUT/stim/$name.txt"           # large; regenerated from the seed
}
for cal in IN-1 IN-8 IN-MIX random; do
  for s in $SEEDS; do
    run "none_${cal}_s$s" --mode none --cal $cal --seed $s --cycles $CYCLES &
    run "split_${cal}_s$s" --mode split --cal $cal --seed $s --cycles $CYCLES &
  done
  run "directed_${cal}" --mode split --cal $cal --seed 7 --directed &
  wait
done
python3 - "$OUT" <<'EOF'
import glob, json, os, sys
out = sys.argv[1]
rows = [json.load(open(f)) for f in sorted(glob.glob(os.path.join(out, "rep", "*.json")))]
tot = {}
lines = ["| Run | Cal | Good frames right / all | Wrong or missing | Other port | Extra | Short frames (2+ beats, idle between, with a good ending in the beat) | Verdict |",
         "| --- | --- | --- | --- | --- | --- | --- | --- |"]
for r in rows:
    n = os.path.basename(r["stim"])
    lines.append(f"| {n} | {r['cal']} | {r['good_ok']} / {r['good']} | {r['good_fail']} | {r['good_port_moved']} | "
                 f"{r['extra_results']} | {r['shorts']} ({r['shorts_split']}, {r['shorts_idle_between']}, "
                 f"{r['two_endings_with_short']}) | {r['verdict']} |")
v = "PASS" if all(r["verdict"] == "PASS" for r in rows) else "FAIL"
lines.append("")
lines.append(f"Overall: {v} ({sum(r['good_ok'] for r in rows)} of {sum(r['good'] for r in rows)} good frames right, "
             f"{sum(r['shorts'] for r in rows)} short frames, {sum(r['shorts_split'] for r in rows)} of them over 2+ beats)")
open(os.path.join(out, "summary.md"), "w").write("\n".join(lines) + "\n")
print("\n".join(lines[-1:]))
EOF
