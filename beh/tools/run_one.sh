#!/usr/bin/env bash
# Rerun one Step 1 run in simulation (no Lean judging).
#
#   beh/tools/run_one.sh <build> <run> [--fst | --decode] [--txpack rtl|beh] [--rxunpack rtl|beh] [--cov]
#
#   build: 16x2, 8x4 or 4x6;  run: a run name of the summary, e.g. s1_txCard1,
#   rnd_mx1x16TInterleaved_s1_lb (8x4 and 4x6 names carry their _S8x4 / _S4x6 suffix).
#   --fst: waveform build; also writes an FST of every signal.
#   --decode: (implies --fst; off by default) the waveform build with the decoded rows of
#          tb_top.u_wave (tb/wave_decode_<build>.sv) and the VaporView session <run>.json next to
#          the FST (tools/wave_session.py: the rows the run's example trace lists, as Grass shows them).
#   --txpack: the tx_pack in mac_top: rtl (rtl/tx_pack.sv and its SVA binds; the default once
#             rtl/tx_pack.sv exists) or beh (the behavioral beh/tx_pack.sv).
#   --rxunpack: the rx_unpack: rtl (rtl/rx_unpack.sv and its SVA binds; the default once
#             rtl/rx_unpack.sv exists) or beh (beh/rx_unpack.sv).
#   --cov: coverage build (line and toggle); also writes <run>.dat (verilator_coverage input).
#
# Stimulus: beh/run/stim/<build>/<run>.stim (beh/tools/run_all.py's), else the committed
# beh/results/stim/<build>/<run>.stim.gz.
# Builds the Verilator 5.046 binary on first use (beh/run/build/<variant>[_fst|_cov]_<build>, variant
# beh, txrtl_rxbeh, txbeh_rxrtl or txrtl_rxrtl; the same command as run_all.py), then writes
# beh/run/one/<variant>/<build>/<run>.log, .dump (boundary dump for beh/tools/replay.py) and .fst / .dat.
# Sim and the Lean judge together:
#   python3 beh/tools/run_all.py --builds <build> --only '^<run>$' --skip-stim [--txpack rtl|beh] [--rxunpack rtl|beh]
set -euo pipefail
[ $# -ge 2 ] || { sed -n 2,24p "$0"; exit 2; }
build=$1; run=$2; shift 2
fst=0; cov=0; decode=0; txpack=""; rxunpack=""
while [ $# -gt 0 ]; do
  case $1 in
    --fst) fst=1;;
    --decode) fst=1; decode=1;;
    --cov) cov=1;;
    --txpack) txpack=$2; shift;;
    --txpack=*) txpack=${1#--txpack=};;
    --rxunpack) rxunpack=$2; shift;;
    --rxunpack=*) rxunpack=${1#--rxunpack=};;
    *) echo "unknown option $1"; exit 2;;
  esac
  shift
done
case $build in 16x2|8x4|4x6) ;; *) echo "build must be 16x2, 8x4 or 4x6"; exit 2;; esac
here=$(cd "$(dirname "$0")/.." && pwd)            # beh/
[ -n "$txpack" ] || txpack=$(cd "$here" && python3 -c "import sys; sys.path.insert(0,'tools'); import run_all; print(run_all.default_txpack())")
case $txpack in rtl|beh) ;; *) echo "--txpack must be rtl or beh"; exit 2;; esac
[ -n "$rxunpack" ] || rxunpack=$(cd "$here" && python3 -c "import sys; sys.path.insert(0,'tools'); import run_all; print(run_all.default_rxunpack())")
case $rxunpack in rtl|beh) ;; *) echo "--rxunpack must be rtl or beh"; exit 2;; esac
var=$(cd "$here" && python3 -c "import sys; sys.path.insert(0,'tools'); import run_all; print(run_all.variant('$txpack', '$rxunpack'))")
out=$here/run/one/$var/$build; mkdir -p "$out"
# 8x4 and 4x6 run names end in _S8x4 / _S4x6: add the suffix when it is left off
if [ "$build" != 16x2 ] && [[ "$run" != *_S$build ]] && [ ! -f "$here/run/stim/$build/$run.stim" ] \
   && [ ! -f "$here/results/stim/$build/$run.stim.gz" ]; then
  run=${run}_S$build
fi
stim=$here/run/stim/$build/$run.stim
if [ ! -f "$stim" ]; then
  gz=$here/results/stim/$build/$run.stim.gz
  [ -f "$gz" ] || { echo "no stimulus for $run on $build ($gz)"; exit 2; }
  stim=$out/$run.stim; gunzip -c "$gz" > "$stim"
fi
read -r mode obj cmd < <(cd "$here" && python3 -c "
import sys; sys.path.insert(0, 'tools'); import run_all
m, o, c = run_all.build_cmd('$build', False, '$txpack', fst=bool($fst), cov=bool($cov), rxunpack='$rxunpack', decode=bool($decode))
print(m, o, ' '.join(c))")
plus=()
# the FST is written under a temporary name and renamed when the run ends, so a viewer that has
# <run>.fst open never reads a half-written file
[ $fst = 1 ] && { rm -f "$out/$run.fst.part"; plus+=(+fst="$out/$run.fst.part"); }
[ $cov = 1 ] && plus+=(+verilator+coverage+file+"$out/$run.dat")
module load verilator/5.046 >/dev/null 2>&1 || true
stale=0
[ -x "$here/$obj/tb" ] || stale=1
for f in $cmd; do                         # rebuild when a source is newer than the binary
  case $f in *.sv) [ "$here/$f" -nt "$here/$obj/tb" ] && stale=1;; esac
done
if [ $stale = 1 ]; then
  echo "building $obj (log $here/run/log/build_${mode}_$build.log)"
  mkdir -p "$here/run/log" "$here/$obj"
  (cd "$here" && $cmd) > "$here/run/log/build_${mode}_$build.log" 2>&1
fi
"$here/$obj/tb" +stim="$stim" +dump="$out/$run.dump" "${plus[@]}" 2>&1 | tee "$out/$run.log" | grep -E "TB-END|TB-TXPACK|TB-RXUNPACK|CHECK-FAIL" || true
echo "log $out/$run.log (tx_pack: $txpack, rx_unpack: $rxunpack)"
[ $fst = 1 ] && [ -f "$out/$run.fst.part" ] && mv -f "$out/$run.fst.part" "$out/$run.fst"
[ $fst = 1 ] && echo "fst $out/$run.fst"; [ $cov = 1 ] && echo "coverage $out/$run.dat"
# VaporView session <run>.json next to the FST: the example trace's required rows, decoded rows as text
[ $decode = 1 ] && { python3 "$here/tools/wave_session.py" "$out/$run.fst" --build "$build" --run "$run" || echo "wave_session.py failed"; }
true
