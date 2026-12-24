#!/usr/bin/env bash
# run.sh: synthesize a Pilot B RTL block onto ASAP7, count its logic levels, and (full flow)
# insert scan, place it and time it at 640 ps.
#
#   syn/run.sh MODULE SEG_W [options]
#     MODULE              tx_pack | rx_unpack   (source rtl/<MODULE>.sv; SYN_RTL=<file> overrides)
#     SEG_W               16 | 8 | 4            (builds 16x2, 8x4, 4x6)
#     --fast              synthesis + levels only (no OpenROAD): the gated level table in
#                         about the Yosys time (tx_pack ~13-16 min, ABC is ~95 % of it)
#     --quick             as --fast with a single-pass ABC script: a few minutes; its levels
#                         are indicative only (not the gated recipe); output name gets _quick
#     --tag NAME          output name suffix (default none)
#     --define NAME=VALUE a Verilog define for the frontend (repeatable; recorded in the run line)
#     --depth 2|4         RX_DF_SLOT_DEPTH (ruling E11 correction 2): --define
#                         MAC_RX_DF_SLOT_DEPTH=N; depth 4 adds _d4 to the output name (2 is the
#                         default and adds nothing)
#     --corner TT|SS|FF   ASAP7 liberty corner (default TT: 0.70 V, 25 C)
#     --vt R|L|SL         threshold flavour (default R = RVT)
#     --adder-map 0|1     0 (default, the gated recipe): no FA/HA mapping, ABC maps the
#                         Kogge-Stone carries; 1: ORFS FA/HA mapping (ripple carries; comparison)
#     --stage synth|pnr|all   full flow parts: Yosys only, OpenROAD only (existing netlist), both
#     --stage netlist     OpenROAD on the existing Yosys netlist up to stage 1 only (buffered,
#                         before scan): writes <MODULE>_netlist.v, reports_netlist/ (compared
#                         with the full run's reports/), reports/netlist_buffering.txt; then the
#                         levels of every netlist present (mapped, netlist, final) and the report
#
# Outputs (NAME = MODULE_BUILD[_TAG][_quick][_dDEPTH]):
#   syn/out/NAME/                 src/ (the RTL snapshot synthesized), logs/, reports/,
#                                 netlists, metrics.json
#   syn/levels_NAME.json          every start/end pair, the gate verdict
#   syn/report_NAME.md            the report (with the ten widest fanouts before buffering,
#                                 syn/scripts/fanout.py; uec_mac)
#   syn/fanout_NAME.json          those fanouts
# Runs of different modules, builds or tags use separate directories and can run at once; a
# second run on the same NAME waits for nothing: it stops (lock file syn/out/NAME/.lock).
set -euo pipefail

# The body is one function, read whole before it runs (editing this file mid-run is safe).
main() {
SYN_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO=$(cd "$SYN_DIR/.." && pwd)

MODULE=${1:-}
case "$MODULE" in
  tx_pack|rx_unpack) shift ;;
  *) echo "usage: syn/run.sh tx_pack|rx_unpack 16|8|4 [--fast|--quick] [--tag NAME] ..." >&2; exit 2 ;;
esac
SEG_W=16
CORNER=TT
VT=R
TAG=
STAGE=all
MODE=full
DEFINES=()
DEPTH=
export SYN_ADDER_MAP=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    16|8|4) SEG_W=$1 ;;
    --fast) MODE=fast ;;
    --quick) MODE=quick ;;
    --corner) CORNER=$2; shift ;;
    --vt) VT=$2; shift ;;
    --tag) TAG=$2; shift ;;
    --define) DEFINES+=("$2"); shift ;;
    --depth) DEPTH=$2; DEFINES+=("MAC_RX_DF_SLOT_DEPTH=$2"); shift ;;
    --stage) STAGE=$2; shift ;;
    --adder-map) SYN_ADDER_MAP=$2; shift ;;
    *) echo "run.sh: unknown argument $1" >&2; exit 2 ;;
  esac
  shift
done
case "$SEG_W" in 16) BUILD=16x2 ;; 8) BUILD=8x4 ;; 4) BUILD=4x6 ;; esac
case "${DEPTH:-2}" in 2|4) ;; *) echo "run.sh: --depth 2|4 (ruling E11 correction 2)" >&2; exit 2 ;; esac
NAME=${MODULE}_$BUILD${TAG:+_$TAG}
[[ -n $DEPTH && $DEPTH != 2 ]] && NAME=${NAME}_d$DEPTH
export SYN_DEFINES="${DEFINES[*]:-}"
[[ $MODE == quick ]] && NAME=${NAME}_quick
case "$MODULE" in
  tx_pack)   GATE_INPUTS="txc_*" ;;   # IF-TXC pins, as if driven straight from client flops
  rx_unpack) GATE_INPUTS="rx_wf_mem*" ;;   # mac_core's RX data FIFO storage flops (E11 read
                                           # correction: the gate includes the paths from it)
  *)         GATE_INPUTS="" ;;
esac

# Tools (module system of this host).
if ! command -v yosys >/dev/null 2>&1 || ! command -v openroad >/dev/null 2>&1; then
  if type module >/dev/null 2>&1; then
    module load yosys openroad >/dev/null 2>&1
  fi
fi
command -v yosys >/dev/null || { echo "run.sh: needs yosys on PATH (module load yosys openroad)" >&2; exit 2; }

ORFS=${ORFS:-/mnt/hw/tools/default-eda-toolchain/payloads/orfs/26Q4-529-gf5504444e/flow}
export REPO MODULE SEG_W BUILD CORNER VT SYN_DIR
export PLAT=$ORFS/platforms/asap7
export SCRIPTS=$ORFS/scripts
export LIB_DIR=$PLAT/lib/NLDM
export PERIOD_PS=640
export OUT=$SYN_DIR/out/$NAME
export SCAN_MAX_LEN=${SYN_SCAN_MAX_LEN:-256}
export CORE_UTIL=${SYN_CORE_UTIL:-45}
export SYN_ABC_SCRIPT=
[[ $MODE == quick ]] && SYN_ABC_SCRIPT=$SYN_DIR/scripts/abc_quick.script
unset SDC   # dft_sta.tcl reads $SDC only when set (tests); the flow uses constraints/<MODULE>.sdc
mkdir -p "$OUT/logs" "$OUT/reports" "$OUT/src"

exec 9> "$OUT/.lock"
flock -n 9 || { echo "run.sh: $NAME is already running (lock $OUT/.lock)" >&2; exit 3; }

RUN_YOSYS=0
if [[ $MODE != full || $STAGE == synth || $STAGE == all ]]; then RUN_YOSYS=1; fi
export RTL=$OUT/src/$MODULE.sv
export PKG=$OUT/src/mac_top_pkg.sv
if [[ $RUN_YOSYS == 1 ]]; then
  # Snapshot the sources: the RTL may change while this run works.
  SRC=${SYN_RTL:-$REPO/rtl/$MODULE.sv}
  [[ -f $SRC ]] || { echo "run.sh: no RTL $SRC" >&2; exit 2; }
  cp "$SRC" "$RTL"
  cp "$REPO/beh/mac_top_pkg.sv" "$PKG"
  rm -f "$OUT"/*.json "$OUT"/*.v
  {
    echo "module=$MODULE build=$BUILD SEG_W=$SEG_W mode=$MODE corner=$CORNER vt=$VT period=${PERIOD_PS}ps"
    echo "rtl: ${SRC#$REPO/} sha256 $(sha256sum "$RTL" | cut -c1-16) (git $(git -C "$REPO" describe --tags --always --dirty 2>/dev/null))"
    echo "pkg: beh/mac_top_pkg.sv sha256 $(sha256sum "$PKG" | cut -c1-16)"
    echo "adder_map: $SYN_ADDER_MAP"
    echo "abc_script: ${SYN_ABC_SCRIPT:-ORFS abc_speed.script}"
    echo "gate_inputs: ${GATE_INPUTS:-none}"
    echo "defines: ${SYN_DEFINES:-none}"
    echo "yosys: $(yosys -V)"
    echo "orfs: $ORFS"
    echo "date: $(date -Iseconds)"
  } > "$OUT/logs/versions.txt"
else
  [[ -f $RTL && -f $OUT/${MODULE}_syn.v ]] || {
    echo "run.sh: --stage pnr|netlist needs a synthesized $NAME (run --stage synth first)" >&2; exit 2; }
fi

LEVELS_ARGS=(--gate-inputs "$GATE_INPUTS")

if [[ $RUN_YOSYS == 1 ]]; then
  echo "[run.sh] $NAME: yosys"
  /usr/bin/time -f "%e s, %M KB" -o "$OUT/logs/yosys.time" \
    yosys -c "$SYN_DIR/scripts/synth.tcl" -l "$OUT/logs/yosys.log" > /dev/null
fi

if [[ $MODE != full || $STAGE == synth ]]; then
  echo "[run.sh] $NAME: logic levels of the mapped netlist"
  /usr/bin/time -f "%e s, %M KB" -o "$OUT/logs/levels.time" \
    python3 "$SYN_DIR/scripts/levels.py" "$OUT" "$MODULE" "$SEG_W" "$SYN_DIR/levels_$NAME.json" \
      "${LEVELS_ARGS[@]}" --mapped-only > "$OUT/logs/levels.log" 2>&1
  python3 "$SYN_DIR/scripts/report.py" "$OUT" "$SYN_DIR/report_$NAME.md" "$SYN_DIR/levels_$NAME.json"
  # uec_mac: the widest fanouts before buffering (mapped netlist), appended to the report
  python3 "$SYN_DIR/scripts/fanout.py" "$OUT" "$MODULE" "$SYN_DIR/fanout_$NAME.json" --seg-w "$SEG_W" \
    --report "$SYN_DIR/report_$NAME.md" > "$OUT/logs/fanout.log" 2>&1 || echo "run.sh: fanout.py failed (see $OUT/logs/fanout.log)"
  grep "GATE" "$OUT/logs/levels.log" || true
fi

if [[ $MODE == full && $STAGE == netlist ]]; then
  command -v openroad >/dev/null || { echo "run.sh: needs openroad on PATH" >&2; exit 2; }
  python3 "$SYN_DIR/scripts/patch_scan_lib.py" \
    "$LIB_DIR/asap7sc7p5t_SEQ_${VT}VT_${CORNER}_nldm_220123.lib" "$OUT/seq_scan.lib" \
    > "$OUT/logs/patch_scan_lib.log"
  {
    echo "netlist_stage_openroad: $(openroad -version 2>/dev/null | tail -1)"
    echo "netlist_stage_date: $(date -Iseconds)"
  } >> "$OUT/logs/versions.txt"
  echo "[run.sh] $NAME: openroad up to the netlist stage (stage 1)"
  rm -rf "$OUT/reports_netlist"
  SYN_STOP_AFTER=netlist SYN_REP_DIR="$OUT/reports_netlist" \
    /usr/bin/time -f "%e s, %M KB" -o "$OUT/logs/openroad_netlist.time" \
    openroad -no_init -exit "$SYN_DIR/scripts/dft_sta.tcl" > "$OUT/logs/openroad_netlist.log" 2>&1
  python3 "$SYN_DIR/scripts/buffering.py" "$OUT" "$MODULE" "$OUT/reports_netlist" \
    "$OUT/logs/openroad_netlist.log"
  echo "[run.sh] $NAME: logic levels (mapped, netlist and final netlists)"
  /usr/bin/time -f "%e s, %M KB" -o "$OUT/logs/levels.time" \
    python3 "$SYN_DIR/scripts/levels.py" "$OUT" "$MODULE" "$SEG_W" "$SYN_DIR/levels_$NAME.json" \
      "${LEVELS_ARGS[@]}" > "$OUT/logs/levels.log" 2>&1
  python3 "$SYN_DIR/scripts/report.py" "$OUT" "$SYN_DIR/report_$NAME.md" "$SYN_DIR/levels_$NAME.json"
  # uec_mac: the widest fanouts before buffering (mapped netlist), appended to the report
  python3 "$SYN_DIR/scripts/fanout.py" "$OUT" "$MODULE" "$SYN_DIR/fanout_$NAME.json" --seg-w "$SEG_W" \
    --report "$SYN_DIR/report_$NAME.md" > "$OUT/logs/fanout.log" 2>&1 || echo "run.sh: fanout.py failed (see $OUT/logs/fanout.log)"
  grep "GATE" "$OUT/logs/levels.log" || true
fi

if [[ $MODE == full && ( $STAGE == pnr || $STAGE == all ) ]]; then
  command -v openroad >/dev/null || { echo "run.sh: needs openroad on PATH" >&2; exit 2; }
  # ASAP7's SDFH/SDFL scan flops get the liberty test_cell group OpenROAD's DFT needs.
  python3 "$SYN_DIR/scripts/patch_scan_lib.py" \
    "$LIB_DIR/asap7sc7p5t_SEQ_${VT}VT_${CORNER}_nldm_220123.lib" "$OUT/seq_scan.lib" \
    > "$OUT/logs/patch_scan_lib.log"
  {
    echo "openroad: $(openroad -version 2>/dev/null | tail -1)"
    echo "scan_max_len: $SCAN_MAX_LEN"
    echo "core_util: $CORE_UTIL"
    echo "pnr_date: $(date -Iseconds)"
  } >> "$OUT/logs/versions.txt"
  echo "[run.sh] $NAME: openroad (scan, place, repair, STA)"
  /usr/bin/time -f "%e s, %M KB" -o "$OUT/logs/openroad.time" \
    openroad -no_init -exit "$SYN_DIR/scripts/dft_sta.tcl" > "$OUT/logs/openroad.log" 2>&1
  echo "[run.sh] $NAME: logic levels (mapped and final netlists)"
  /usr/bin/time -f "%e s, %M KB" -o "$OUT/logs/levels.time" \
    python3 "$SYN_DIR/scripts/levels.py" "$OUT" "$MODULE" "$SEG_W" "$SYN_DIR/levels_$NAME.json" \
      "${LEVELS_ARGS[@]}" > "$OUT/logs/levels.log" 2>&1
  python3 "$SYN_DIR/scripts/report.py" "$OUT" "$SYN_DIR/report_$NAME.md" "$SYN_DIR/levels_$NAME.json"
  # uec_mac: the widest fanouts before buffering (mapped netlist), appended to the report
  python3 "$SYN_DIR/scripts/fanout.py" "$OUT" "$MODULE" "$SYN_DIR/fanout_$NAME.json" --seg-w "$SEG_W" \
    --report "$SYN_DIR/report_$NAME.md" > "$OUT/logs/fanout.log" 2>&1 || echo "run.sh: fanout.py failed (see $OUT/logs/fanout.log)"
  grep "GATE" "$OUT/logs/levels.log" || true
fi
echo "[run.sh] $NAME: done -> ${OUT#$REPO/}"
}
main "$@"
exit $?
