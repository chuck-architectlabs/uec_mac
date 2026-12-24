#!/usr/bin/env python3
"""Write the VaporView session for a run's waveform: <run>.json next to <run>.fst.

    python3 beh/tools/wave_session.py beh/run/one/<variant>/<build>/<run>.fst [--build B] [--run NAME]

run_one.sh --fst calls it. Opening <run>.fst in VaporView then offers to load the session (setting
vaporview.promptLoadSettings: Ask, the default; Always loads it without asking).

The session shows the rows the run's example trace lists in `required`, one group per interface
(IF-TXC, IF-BP, IF-RXC, IF-PTX, IF-PRX, IF-RAM, STAT-TX, STAT-RX, ERR-TX, ERR-RX, configuration, debug
rows) in Grass's pin order, each decoded field right after its pin. The rows come from the Step 0
trace the stimulus came from (its sidecar's source_path), or, for a run with no Step 0 trace
(random, sweep, coverage, reset runs), the rows replay.py's judged trace lists (cards.required:
TX_REQUIRED + RX_REQUIRED, the debug rows and each map port's cfg rows). As in Grass:
  - pins in the radix of spec/formal/Examples/display.json; a pin with several multi-bit lanes
    (txc_eop_bytes, stat_txw_kind, err_txr_code, ...) as a group of its lanes, lane 0 first;
  - per-port rows cfg_port_en_tx[q], cfg_port_en_rx[q], cfg_port_speed[q], pcs_map_member[q] as
    bit ranges of the pins;
  - the decoded fields (txIn.answer, txIn.fcsCtrl, txIn.txwKind, txIn.txrKind, txIn.errw, txIn.errr,
    rxIn.prx, rxIn.rxcCause, rxIn.statCause, rxIn.err, rxIn.errCore) and the debug rows (ptxCols,
    prxCols, ptxFrames, prxFrames, txcSegs, rxcSegs) from tb_top.u_wave (tb/wave_decode_<build>.sv,
    waveform build only) in VaporView's ASCII format: "0xFB (/S/)", "GENERATE", "[ERR_CHAR, FCS]";
  - rxcPair and prxBucket (the Lean RX model's checks) are not in the simulation: a separator says so.
A group "clock, reset, cycle" comes first; cycle (tb_top.u_wave.cycle) is the boundary dump's line
for each clock period, rising edge to rising edge (tb_top samples line n 1 ns before the edge that
ends it), the cycle number the Lean judge and Grass use for this run.
"""
import argparse
import gzip
import json
import os
import re
import struct
import sys
import zlib

BEH = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(BEH)
sys.path.insert(0, os.path.join(BEH, "tools"))
import common  # noqa: E402

OUT_N = 16
MAX_PORTS = 8
TOP = ["tb_top"]
WAVE = ["tb_top", "u_wave"]
VAPORVIEW_VERSION = "1.6.1"
DECODED_COLOR = 2     # VaporView color 3 for the decoded text rows

FMT = {"bin": "binary", "dec": "decimal", "hex": "hexadecimal"}
HEX_PINS = {"txc_data", "rxc_data", "ptx_d", "prx_d", "ram_wdata", "ram_rdata"}

# ---------------------------------------------------------------- FST hierarchy (names and widths)


def _lz4_block(src):
    dst = bytearray()
    i = 0
    while i < len(src):
        tok = src[i]
        i += 1
        lit = tok >> 4
        if lit == 15:
            while True:
                b = src[i]
                i += 1
                lit += b
                if b != 255:
                    break
        dst += src[i:i + lit]
        i += lit
        if i >= len(src):
            break
        off = src[i] | (src[i + 1] << 8)
        i += 2
        ml = tok & 15
        if ml == 15:
            while True:
                b = src[i]
                i += 1
                ml += b
                if b != 255:
                    break
        ml += 4
        start = len(dst) - off
        for k in range(ml):
            dst.append(dst[start + k])
    return bytes(dst)


def _varint(b, i):
    v = s = 0
    while True:
        x = b[i]
        i += 1
        v |= (x & 0x7F) << s
        s += 7
        if not x & 0x80:
            return v, i


def fst_vars(path):
    """{(scope, ..., name): width} of every variable in the FST's hierarchy."""
    b = open(path, "rb").read()
    hier, i = None, 0
    while i < len(b):
        typ = b[i]
        ln = struct.unpack(">Q", b[i + 1:i + 9])[0]
        body = b[i + 9:i + 1 + ln]
        if typ == 4:                                   # FST_BL_HIER (gzip)
            hier = zlib.decompress(body[8:], 16 + zlib.MAX_WBITS)
        elif typ == 6:                                 # FST_BL_HIER_LZ4
            hier = _lz4_block(body[8:])
        elif typ == 7:                                 # FST_BL_HIER_LZ4DUO
            hier = _lz4_block(_lz4_block(body[16:]))
        i += 1 + ln
    if hier is None:
        raise SystemExit(f"{path}: no hierarchy block")
    out, scope, i = {}, [], 0

    def cstr(i):
        j = hier.index(b"\0", i)
        return hier[i:j].decode("latin1"), j + 1
    while i < len(hier):
        t = hier[i]
        i += 1
        if t == 254:                                   # scope: type, name, component
            i += 1
            name, i = cstr(i)
            _, i = cstr(i)
            scope.append(name)
        elif t == 255:                                 # upscope
            scope.pop()
        elif t == 252:                                 # attribute begin: type, subtype, name, arg
            i += 2
            _, i = cstr(i)
            _, i = _varint(hier, i)
        elif t == 253:                                 # attribute end
            pass
        else:                                          # variable: direction, name, length, alias
            i += 1
            name, i = cstr(i)
            width, i = _varint(hier, i)
            _, i = _varint(hier, i)
            out[tuple(scope) + (name.split(" ")[0],)] = width
    return out

# ---------------------------------------------------------------- the rows


def var(scope, name, fmt, label=None, color=None):
    e = {"dataType": "netlist-variable", "name": name, "scopePath": list(scope), "numberFormat": fmt}
    if label is not None:
        e.update(nameType="custom", customName=label)
    else:
        e["nameType"] = "signalName"
    if color is not None:
        e["colorIndex"] = color
    return e


def bits(scope, name, width, msb, lsb, fmt, label):
    return {"dataType": "custom-variable",
            "source": [{"name": name, "scopePath": list(scope), "msb": msb, "lsb": lsb, "signalWidth": width}],
            "numberFormat": fmt, "nameType": "custom", "customName": label}


def group(name, children, collapsed=False):
    return {"dataType": "signal-group", "groupName": name, "collapseState": 1 if collapsed else 2,
            "children": children}


def note(label):
    return {"dataType": "signal-separator", "label": label, "rowHeight": 1}


class Rows:
    def __init__(self, fst, build):
        self.vars = fst_vars(fst)
        self.p = common.build_params(build)
        with open(os.path.join(REPO, "spec", "formal", "Examples", "display.json")) as f:
            self.radix = json.load(f)
        self.missing = []

    def has(self, scope, name):
        return tuple(scope) + (name,) in self.vars

    def width(self, scope, name):
        return self.vars[tuple(scope) + (name,)]

    def text(self, name, label):
        if not self.has(WAVE, name):
            self.missing.append(name)
            return note(f"{label}: not in this waveform (rebuild the waveform binary)")
        return var(WAVE, name, "ascii", label, DECODED_COLOR)

    def lanes_of(self, pin):
        n = self.p["NUM_SEG"]
        per = {"txc_eop_bytes": n, "txc_fcs_ctrl": n, "rxc_eop_bytes": n, "rxc_err_cause": n,
               "stat_txw_port": 2, "stat_txw_kind": 2, "stat_txw_len": 2,
               "stat_txr_port": 3, "stat_txr_kind": 3, "stat_txr_len": 3,
               "err_txr_port": 3, "err_txr_code": 3, "err_txr_addr": 3,
               "err_rx_port": 2, "err_rx_code": 2, "stat_rx_port": 2, "stat_rx_len": 2, "stat_rx_cause": 2}
        return per.get(pin, 1)

    def pin(self, name):
        if not self.has(TOP, name):
            self.missing.append(name)
            return note(f"{name}: not in this waveform")
        w = self.width(TOP, name)
        fmt = FMT.get(self.radix.get(name), "hexadecimal" if w > 1 else "binary")
        if name in HEX_PINS:
            fmt = "hexadecimal"
        if w == 1:
            fmt = "binary"
        n = self.lanes_of(name)
        if n > 1 and w // n > 1:
            lw = w // n
            return group(name, [bits(TOP, name, w, lw * i + lw - 1, lw * i, fmt, f"{name}[{i}]") for i in range(n)])
        return var(TOP, name, fmt, name)

    def per_port(self, base, q):
        if not self.has(TOP, base):
            self.missing.append(f"{base}[{q}]")
            return note(f"{base}[{q}]: not in this waveform")
        w = self.width(TOP, base)
        lw = w // MAX_PORTS
        fmt = "binary" if lw == 1 else FMT.get(self.radix.get(base), "decimal")
        return bits(TOP, base, w, lw * q + lw - 1, lw * q, fmt, f"{base}[{q}]")

    def lanes(self, field, sig, n):
        return group(field, [self.text(f"{sig}_l{i}", f"{field}[{i}]") for i in range(n)])

    def columns(self, field, sig):
        cols = [self.text(f"{sig}_col{j}", f"col {j}") for j in range(OUT_N)]
        lanes = [group(f"col {j} lanes", [self.text(f"{sig}_c{j}_l{k}", f"col {j} lane {k}") for k in range(8)],
                       collapsed=True) for j in range(OUT_N)]
        return group(field, cols + [group(f"{field}: every lane", lanes, collapsed=True)])

    def row(self, name):
        nseg = self.p["NUM_SEG"]
        m = re.fullmatch(r"(\w+)\[(\d+)\]", name)
        if m:
            return self.per_port(m.group(1), int(m.group(2)))
        decoded = {
            "txIn.answer": lambda: self.columns("txIn.answer", "txIn_answer"),
            "rxIn.prx": lambda: self.columns("rxIn.prx", "rxIn_prx"),
            "txIn.fcsCtrl": lambda: self.lanes("txIn.fcsCtrl", "txIn_fcsCtrl", nseg),
            "txIn.txwKind": lambda: self.lanes("txIn.txwKind", "txIn_txwKind", 2),
            "txIn.txrKind": lambda: self.lanes("txIn.txrKind", "txIn_txrKind", 3),
            "txIn.errw": lambda: self.text("txIn_errw", "txIn.errw"),
            "txIn.errr": lambda: self.lanes("txIn.errr", "txIn_errr", 3),
            "rxIn.rxcCause": lambda: self.lanes("rxIn.rxcCause", "rxIn_rxcCause", nseg),
            "rxIn.statCause": lambda: self.lanes("rxIn.statCause", "rxIn_statCause", 2),
            "rxIn.err": lambda: self.lanes("rxIn.err", "rxIn_err", 2),
            "rxIn.errCore": lambda: self.text("rxIn_errCore", "rxIn.errCore"),
        }
        if name in decoded:
            return decoded[name]()
        if name in ("ptxCols", "prxCols", "ptxFrames", "prxFrames", "txcSegs", "rxcSegs"):
            return self.text(name, name)
        if name in ("rxcPair", "prxBucket"):
            return note(f"{name}: Lean RX model row (Grass only, not in the simulation)")
        return self.pin(name)


# ---------------------------------------------------------------- the run's required list

def stim_meta(build, run):
    for d in (os.path.join(BEH, "run", "stim", build), os.path.join(BEH, "results", "stim", build),
              os.path.join(BEH, "run", "stim_cov", build), os.path.join(BEH, "run", "stim_reset", build)):
        p = os.path.join(d, run + ".json")
        if os.path.exists(p):
            with open(p) as f:
                return json.load(f), p
    return {}, None


def map_ports_of(meta, dump):
    if meta.get("map_ports"):
        return sorted(int(q) for q in meta["map_ports"])
    if dump and os.path.exists(dump):
        _, _, cycles = common.read_dump(dump)
        return sorted({q for v in cycles for q in range(MAX_PORTS) if v.get("pcs_map_member", 0) >> q & 1})
    return [0]


def required_of(build, run, dump):
    """(required list, where it came from)."""
    meta, _ = stim_meta(build, run)
    src = meta.get("source_path")
    if src:
        path = src if os.path.isabs(src) else os.path.join(REPO, src)
        if os.path.exists(path):
            with open(path) as f:
                ex = json.load(f)["examples"][0]
            return list(ex["required"]), f"Step 0 trace {ex['name']} ({os.path.relpath(path, REPO)})"
    common.mac_any()
    import cards
    ports = map_ports_of(meta, dump)
    return (cards.required(cards.TX_REQUIRED + cards.RX_REQUIRED, {q: 0 for q in ports}),
            f"replay.py's judged trace (cards.required, map ports {ports})")


# Interfaces in Grass's pin order (spec/formal Signals: IF-TXC, IF-BP, IF-RXC, IF-PTX, IF-PRX, IF-RAM,
# cfg, STAT, ERR); each required row goes to its interface's group, decoded fields right after their pin.
IFACES = [("IF-TXC", ("txc_",)), ("IF-BP", ("txc_bp",)), ("IF-RXC", ("rxc_",)), ("IF-PTX", ("ptx_",)),
          ("IF-PRX", ("prx_",)), ("IF-RAM", ("ram_",)), ("STAT-TX", ("stat_tx",)), ("STAT-RX", ("stat_rx",)),
          ("ERR-TX", ("err_tx",)), ("ERR-RX", ("err_rx", "err_core")),
          ("configuration", ("cfg_", "pcs_map_member")), ("debug rows", ())]
ANCHOR = {"txIn.fcsCtrl": "txc_fcs_ctrl", "txIn.answer": "ptx_c", "txIn.txwKind": "stat_txw_kind",
          "txIn.txrKind": "stat_txr_kind", "txIn.errw": "err_txw_code", "txIn.errr": "err_txr_addr",
          "rxIn.prx": "prx_c", "rxIn.rxcCause": "rxc_err_cause", "rxIn.statCause": "stat_rx_cause",
          "rxIn.err": "err_rx_code", "rxIn.errCore": "err_core_code"}
DEBUG = ["ptxCols", "prxCols", "ptxFrames", "prxFrames", "txcSegs", "rxcSegs", "rxcPair", "prxBucket"]


def pin_order():
    """Grass's row order of the pins (the Signals structure), from any Step 0 trace."""
    d = os.path.join(REPO, "spec", "formal", "run", "build", "vera2", "traces")
    for f in ("txCard1.json", "card29Bp_thres4_R0.json"):
        p = os.path.join(d, f)
        if os.path.exists(p):
            with open(p) as fh:
                return [r["name"] for r in json.load(fh)["examples"][0]["rows"] if r.get("kind") == "signal"]
    return []


def arrange(req):
    """[(interface, [required names in order])]."""
    order = {n: i for i, n in enumerate(pin_order())}
    def key(name):
        if name in DEBUG:
            return ("debug rows", DEBUG.index(name), 0, 0)
        m = re.fullmatch(r"(\w+)\[(\d+)\]", name)
        base, q = (m.group(1), int(m.group(2))) if m else (name, 0)
        sub = 0
        if base in ANCHOR:
            base, sub = ANCHOR[base], 1
        iface = next((n for n, pre in IFACES if base == "txc_bp" and n == "IF-BP"
                      or base != "txc_bp" and any(base.startswith(p) for p in pre)), "other")
        # per-port cfg rows: port by port, in pin order within a port
        if iface == "configuration":
            return (iface, q, order.get(base, 999), sub)
        return (iface, order.get(base, 999), sub, q)
    out = {}
    for n in sorted(req, key=key):
        out.setdefault(key(n)[0], []).append(n)
    names = [n for n, _ in IFACES] + ["other"]
    return [(i, out[i]) for i in names if i in out]


def session(fst, build, run):
    rows = Rows(fst, build)
    dump = os.path.splitext(fst)[0] + ".dump"
    req, origin = required_of(build, run, dump)
    head = group("clock, reset, cycle", [
        var(TOP, "clk", "binary", "clk"),
        var(WAVE, "cycle", "decimal", "cycle (dump line)"),
        var(TOP, "rst_txc_n", "binary", "rst_txc_n"),
        var(TOP, "rst_core_n", "binary", "rst_core_n"),
    ])
    sig = [head] + [group(iface, [rows.row(n) for n in names]) for iface, names in arrange(req)]
    doc = {"extensionVersion": VAPORVIEW_VERSION, "fileName": os.path.abspath(fst), "displayTimeUnit": "ns",
           "displayedSignals": sig}
    return doc, origin, rows.missing, len(req)


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("fst")
    ap.add_argument("--build")
    ap.add_argument("--run")
    ap.add_argument("--out")
    a = ap.parse_args(argv)
    fst = os.path.abspath(a.fst)
    run = a.run or os.path.splitext(os.path.basename(fst))[0]
    build = a.build or os.path.basename(os.path.dirname(fst))
    if build not in ("16x2", "8x4", "4x6"):
        raise SystemExit(f"build {build!r}: give --build 16x2|8x4|4x6")
    doc, origin, missing, n = session(fst, build, run)
    out = a.out or os.path.splitext(fst)[0] + ".json"
    with open(out, "w") as f:
        json.dump(doc, f, indent=1)
    print(f"session {out}: {n} rows from {origin}" + (f"; not in the waveform: {', '.join(missing)}" if missing else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
