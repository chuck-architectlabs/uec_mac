"""Shared pieces of the Step 1 behavioral mac_top flow (beh/tools).

- Paths, builds and their parameters.
- Step 0 trace reader: spec/formal/run/build/vera2/traces/<name>.json, every
  pin per cycle as the flat bus value mac_top has (lane i of a W-bit field in
  bits i*W+W-1:i*W, lane 0 lowest).
- The stimulus file (beh/tb/stim_pkg.sv reads it; format in beh/tb/README.md)
  and its sidecar JSON (source, params, what the good-only filter left out).
- The boundary dump (beh/tb/tb_top.sv writes it): header with each field's
  name and width, then one line per cycle, hex values or "=" (unchanged).
- Dump -> Lean `Cyc` fields and per-port `PCfgV` changes (Examples/Support.lean).

Nothing here edits spec/: the Step 0 generators (spec/formal/Examples/gen) are
imported read-only, after MAC_BUILD selects the build (mac.py reads it at import).
"""

import json
import os
import sys

sys.dont_write_bytecode = True      # importing spec/formal/Examples/gen must not write into spec/

HERE = os.path.dirname(os.path.abspath(__file__))
BEH = os.path.dirname(HERE)
REPO = os.path.dirname(BEH)
FORMAL = os.path.join(REPO, "spec", "formal")
GEN = os.path.join(FORMAL, "Examples", "gen")
TRACES = os.path.join(FORMAL, "run", "build", "vera2", "traces")
RUN = os.path.join(BEH, "run")
NS = "mac_top_pack_unpack_pilot.spec.formal.Examples"

BUILDS = ["16x2", "8x4", "4x6"]
MAX_PORTS, OUT_N, AW, MC_LIST_N, PW, LEN_W, UADDR_W = 8, 16, 8, 8, 3, 14, 13


def build_params(build):
    seg_w, num_seg = (int(x) for x in build.split("x"))
    eop_w = (8 * seg_w).bit_length() - 1
    return dict(SEG_W=seg_w, NUM_SEG=num_seg, IN_W=seg_w * num_seg, EOP_BYTES_W=eop_w, SEG_B=8 * seg_w)


def suffix(build):
    """Step 0 trace name suffix of a build: none on 16x2."""
    return "" if build == "16x2" else "_S" + build


def build_of_trace(name):
    for b in ("8x4", "4x6"):
        if name.endswith("_S" + b):
            return b
    return "16x2"


def use_build(build):
    """Select the build for the Step 0 generator modules, then import them."""
    os.environ["MAC_BUILD"] = build
    if GEN not in sys.path:
        sys.path.insert(0, GEN)
    import mac  # noqa: F401
    assert (mac.SEG_W, mac.NUM_SEG) == tuple(int(x) for x in build.split("x")), \
        "mac.py was imported for another build in this process"
    return mac


def mac_any():
    """mac.py for its build-independent helpers (rx_outcome, crc, packet ...),
    whatever build it was imported for."""
    if "mac" in sys.modules:
        return sys.modules["mac"]
    os.environ.setdefault("MAC_BUILD", "16x2")
    if GEN not in sys.path:
        sys.path.insert(0, GEN)
    import mac
    return mac


# ---------------------------------------------------------------- lanes

def lanes(v, n, w):
    m = (1 << w) - 1
    return [(v >> (i * w)) & m for i in range(n)]


def flat(ls, w):
    out = 0
    for i, x in enumerate(ls):
        out |= (int(x) & ((1 << w) - 1)) << (i * w)
    return out


# ---------------------------------------------------------------- Step 0 traces

def _parse_val(v):
    """A Grass row value: (flat int, width)."""
    if v is None:
        return 0, 0
    if isinstance(v, bool):
        return int(v), 1
    if isinstance(v, int):
        return v, max(1, v.bit_length())
    if isinstance(v, str):
        w, _, x = v.partition("'h")
        return int(x, 16), int(w)
    if isinstance(v, list):
        out, pos = 0, 0
        for x in v:
            val, w = _parse_val(x)
            out |= val << pos
            pos += w
        return out, pos
    raise TypeError(v)


def read_trace(name_or_path):
    """A Step 0 trace: dict(name, params, n, sig {pin: [flat per cycle]},
    width {pin: bits}, rows {name: row}, example)."""
    path = name_or_path if name_or_path.endswith(".json") else os.path.join(TRACES, name_or_path + ".json")
    with open(path) as f:
        d = json.load(f)
    e = d["examples"][0]
    sig, width, rows = {}, {}, {}
    for r in e["rows"]:
        rows[r["name"]] = r
        if r["kind"] != "signal":
            continue
        vals = [_parse_val(v) for v in r["values"]]
        sig[r["name"]] = [v for v, _ in vals]
        width[r["name"]] = max(w for _, w in vals) if vals else 0
    params = {p["name"]: p["value"] for p in e["params"]}
    return dict(name=e["name"], params=params, n=e["length"], sig=sig, width=width, rows=rows, example=e,
                path=path)


def trace_verdict(t):
    """Clause -> actual ('pass'/'fail'), and the failing cycles, of a Step 0 trace."""
    out = {}
    for c in t["example"]["clauses"]:
        out[c["name"]] = (c["actual"], first_failure(c))
    return out


def first_failure(clause):
    cyc = []

    def walk(parts):
        for p in parts:
            for f in p.get("failures") or []:
                if isinstance(f, list) and f and isinstance(f[0], int):
                    cyc.append(f[0])
                elif isinstance(f, int):
                    cyc.append(f)
            walk(p.get("parts") or [])
    walk(clause.get("parts") or [])
    return min(cyc) if cyc else None


# ---------------------------------------------------------------- cfg

CFG_FIELDS = [  # PCfgV key, dump field, lane width (None: one bit per port)
    ("enTx", "cfg_port_en_tx", None), ("enRx", "cfg_port_en_rx", None), ("rst", "cfg_port_rst", None),
    ("speed", "cfg_port_speed", 2), ("base", "cfg_tx_df_base", AW), ("size", "cfg_tx_df_size", AW + 1),
    ("thres", "cfg_stream_thres", 16), ("xoff", "cfg_bp_xoff_thres", 16), ("xon", "cfg_bp_xon_thres", 16),
    ("maxLen", "cfg_max_pkt_bytes", 14), ("macSa", "cfg_mac_sa", 48), ("promisc", "cfg_promisc", None),
    ("mcRxEn", "cfg_mc_rx_en", None), ("mcVld", "cfg_mc_list_vld", MC_LIST_N),
    ("mcAddr", "cfg_mc_list_addr", MC_LIST_N * 48), ("addrCheckEn", "cfg_addr_check_en", None),
    ("dropBadSfd", "cfg_drop_bad_sfd", None), ("dropCtl", "cfg_drop_ctl", None),
    ("inMap", "pcs_map_member", None)]
BOOL_CFG = {"enTx", "enRx", "rst", "promisc", "mcRxEn", "addrCheckEn", "dropBadSfd", "dropCtl", "inMap"}


def cfg_of(vals, q):
    """Port q's PCfgV dict from one cycle's dump/trace field values."""
    c = {}
    for k, f, w in CFG_FIELDS:
        v = vals.get(f, 0)
        if w is None:
            c[k] = bool(v >> q & 1)
        elif k == "mcAddr":
            c[k] = lanes(v >> (q * MC_LIST_N * 48), MC_LIST_N, 48)
        else:
            c[k] = (v >> (q * w)) & ((1 << w) - 1)
    return c


def cfg_to_fields(cfgs):
    """{port: PCfgV dict} (all ports) -> the flat cfg field values."""
    out = {f: 0 for _, f, _ in CFG_FIELDS}
    for q, c in cfgs.items():
        for k, f, w in CFG_FIELDS:
            v = c.get(k, 0)
            if w is None:
                out[f] |= int(bool(v)) << q
            elif k == "mcAddr":
                out[f] |= flat(list(v) + [0] * (MC_LIST_N - len(v)), 48) << (q * MC_LIST_N * 48)
            else:
                out[f] |= (int(v) & ((1 << w) - 1)) << (q * w)
    return out


PCFG_DEFAULT = dict(enTx=False, enRx=False, rst=False, speed=0, base=0, size=0, thres=0, xoff=0, xon=0,
                    maxLen=1518, macSa=0x020000000001, promisc=False, mcRxEn=False, mcVld=0, mcAddr=[0] * 8,
                    addrCheckEn=False, dropBadSfd=False, dropCtl=False, inMap=False)


def norm_cfg(c):
    d = dict(PCFG_DEFAULT)
    d.update(c)
    if "inMap" not in c:
        d["inMap"] = bool(d["enTx"] or d["enRx"])
    d["mcAddr"] = list(d["mcAddr"]) + [0] * (MC_LIST_N - len(d["mcAddr"]))
    return d


# ---------------------------------------------------------------- stimulus

class Stim:
    """One run's stimulus (inputs only). cfg: [(cycle, port, PCfgV dict)];
    cal: 8 x (tx_vld, tx_port, rx_vld, rx_port); txreq: [(vld, port)];
    prx: [(vld, port, c, d)]; beats: [(port, nominal, seg_vld, sop, eop,
    eop_bytes, fcs, data)] (flat values); meta: free JSON."""

    def __init__(self, name, build, R=0, D_BP=2):
        self.name, self.build, self.R, self.D_BP = name, build, R, D_BP
        self.cfg, self.cal, self.txreq, self.prx, self.beats = [], [], [], [], []
        self.loopback = 0
        self.budget = None
        self.meta = {}

    def default_budget(self):
        n = max(len(self.txreq), len(self.prx), max((b[1] for b in self.beats), default=0))
        return max(4000, 3 * n)

    def write(self, path):
        p = build_params(self.build)
        lines = ["STIM 1", f"NAME {self.name}", f"PARAM SEG_W {p['SEG_W']}", f"PARAM NUM_SEG {p['NUM_SEG']}",
                 f"PARAM R {self.R}", f"PARAM D_BP {self.D_BP}", f"PARAM NTX {len(self.txreq)}",
                 f"PARAM NRX {len(self.prx)}", f"PARAM LOOPBACK {self.loopback}",
                 f"PARAM BUDGET {self.budget or self.default_budget()}"]
        for ph, (tv, tp, rv, rp) in enumerate(self.cal):
            lines.append(f"CAL {ph} {int(tv)} {tp} {int(rv)} {rp}")
        for cy, q, c in self.cfg:
            c = norm_cfg(c)
            lines.append("CFG %d %d %d %d %d %d %d %d %d %d %d %d %x %d %d %x %d %d %d %d %x" % (
                cy, q, c["enTx"], c["enRx"], c["rst"], c["speed"], c["base"], c["size"], c["thres"], c["xoff"],
                c["xon"], c["maxLen"], c["macSa"], c["promisc"], c["mcRxEn"], c["mcVld"], c["addrCheckEn"],
                c["dropBadSfd"], c["dropCtl"], c["inMap"], flat(c["mcAddr"], 48)))
        for cy, (v, q) in enumerate(self.txreq):
            lines.append(f"TXREQ {cy} {int(v)} {q}")
        for cy, (v, q, c, d) in enumerate(self.prx):
            lines.append(f"PRX {cy} {int(v)} {q} {c:x} {d:x}")
        for (q, nom, sv, so, eo, eb, fc, dt) in self.beats:
            lines.append(f"BEAT {q} {nom} {sv:x} {so:x} {eo:x} {eb:x} {fc:x} {dt:x}")
        lines.append("END")
        os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
        with open(path, "w") as f:
            f.write("\n".join(lines) + "\n")
        meta = dict(self.meta, name=self.name, build=self.build, R=self.R, D_BP=self.D_BP, loopback=self.loopback,
                    ntx=len(self.txreq), nrx=len(self.prx), beats=len(self.beats))
        with open(os.path.splitext(path)[0] + ".json", "w") as f:
            json.dump(meta, f, indent=1)


def read_meta(stim_path):
    """The stimulus's sidecar JSON; for a stimulus written without one (e.g. by
    another generator in the same format), the fields its PARAM / NAME lines give."""
    side = os.path.splitext(stim_path)[0] + ".json"
    if os.path.exists(side):
        with open(side) as f:
            return json.load(f)
    meta = dict(name=os.path.splitext(os.path.basename(stim_path))[0])
    with open(stim_path) as f:
        for ln in f:
            t = ln.split()
            if not t:
                continue
            if t[0] == "NAME" and len(t) > 1:
                meta["name"] = t[1]
            elif t[0] == "PARAM" and len(t) > 2:
                meta[t[1]] = int(t[2])
            elif t[0] not in ("STIM", "PARAM", "NAME", "#"):
                break
    meta["loopback"] = meta.get("LOOPBACK", 0)
    meta.setdefault("R", 0)
    meta.setdefault("D_BP", 2)
    meta["params"] = dict(SEG_W=meta.get("SEG_W"), NUM_SEG=meta.get("NUM_SEG"), R=meta["R"], D_BP=meta["D_BP"])
    return meta


# ---------------------------------------------------------------- boundary dump

def read_dump(path):
    """(header text, [(name, width)], [ {field: int} per cycle ])."""
    import gzip
    fields, cycles, head = None, [], ""
    prev = None
    with (gzip.open(path, "rt") if path.endswith(".gz") else open(path)) as f:
        for line in f:
            if line.startswith("#DUMP"):
                head = line[1:].strip()
                continue
            if line.startswith("#FIELDS"):
                fields = [(x.rsplit(":", 1)[0], int(x.rsplit(":", 1)[1])) for x in line.split()[1:]]
                continue
            if not line.strip() or line.startswith("#"):
                continue
            tok = line.split()
            cy = int(tok[0])
            assert cy == len(cycles), f"{path}: cycle {cy} out of order"
            vals = {}
            for (fname, _), t in zip(fields, tok[1:]):
                vals[fname] = prev[fname] if t == "=" else int(t, 16)
            assert len(tok) - 1 == len(fields), f"{path}: cycle {cy}: {len(tok) - 1} values"
            cycles.append(vals)
            prev = vals
    return head, fields, cycles


def write_dump(path, fields, cycles, head="mac_top boundary"):
    """Write per-cycle field values in the dump format (tb_top.sv's)."""
    with open(path, "w") as f:
        f.write(f"#DUMP {head}\n")
        f.write("#FIELDS " + " ".join(f"{n}:{w}" for n, w in fields) + "\n")
        prev = None
        for cy, vals in enumerate(cycles):
            toks = [str(cy)]
            for n, _ in fields:
                v = vals.get(n, 0)
                toks.append("=" if prev is not None and prev.get(n, 0) == v else f"{v:x}")
            f.write(" ".join(toks) + "\n")
            prev = vals


def dump_fields(build):
    """The dump's fields and widths for a build, in tb_top.sv's order."""
    p = build_params(build)
    S, IW, EW = p["NUM_SEG"], p["IN_W"], p["EOP_BYTES_W"]
    P = MAX_PORTS
    return [
        ("rst_txc_n", 1), ("rst_core_n", 1),
        ("txc_vld", 1), ("txc_port", PW), ("txc_seg_vld", S), ("txc_sop", S), ("txc_eop", S),
        ("txc_eop_bytes", S * EW), ("txc_fcs_ctrl", S * 2), ("txc_data", IW * 64), ("txc_bp", P),
        ("rxc_vld", 1), ("rxc_port", PW), ("rxc_seg_vld", S), ("rxc_sop", S), ("rxc_eop", S),
        ("rxc_eop_bytes", S * EW), ("rxc_eop_err", S), ("rxc_err_cause", S * 8), ("rxc_data", IW * 64),
        ("ptx_req_vld", 1), ("ptx_req_port", PW), ("ptx_vld", 1), ("ptx_port", PW), ("ptx_d", OUT_N * 64),
        ("ptx_c", OUT_N * 8),
        ("prx_vld", 1), ("prx_port", PW), ("prx_d", OUT_N * 64), ("prx_c", OUT_N * 8),
        ("ram_we", IW), ("ram_waddr", IW * AW), ("ram_wdata", IW * 64), ("ram_re", IW), ("ram_raddr", IW * AW),
        ("ram_rdata", IW * 64), ("ram_uerr", IW),
        ("cfg_port_en_tx", P), ("cfg_port_en_rx", P), ("cfg_port_rst", P), ("cfg_port_speed", P * 2),
        ("cfg_tx_df_base", P * AW), ("cfg_tx_df_size", P * (AW + 1)), ("cfg_stream_thres", P * 16),
        ("cfg_bp_xoff_thres", P * 16), ("cfg_bp_xon_thres", P * 16), ("cfg_max_pkt_bytes", P * 14),
        ("cfg_mac_sa", P * 48), ("cfg_promisc", P), ("cfg_mc_rx_en", P), ("cfg_mc_list_vld", P * MC_LIST_N),
        ("cfg_mc_list_addr", P * MC_LIST_N * 48), ("cfg_addr_check_en", P), ("cfg_drop_bad_sfd", P),
        ("cfg_drop_ctl", P),
        ("err_txw_vld", 1), ("err_txw_port", PW), ("err_txw_code", 10),
        ("err_txr_vld", 3), ("err_txr_port", 3 * PW), ("err_txr_code", 30), ("err_txr_addr", 3 * UADDR_W),
        ("err_rx_vld", 2), ("err_rx_port", 2 * PW), ("err_rx_code", 22),
        ("err_core_vld", 1), ("err_core_port", PW), ("err_core_code", 11),
        ("stat_txw_vld", 2), ("stat_txw_port", 2 * PW), ("stat_txw_kind", 6), ("stat_txw_len", 2 * LEN_W),
        ("stat_txw_mc", 2), ("stat_txw_bc", 2),
        ("stat_txr_vld", 3), ("stat_txr_port", 3 * PW), ("stat_txr_kind", 6), ("stat_txr_len", 3 * LEN_W),
        ("stat_txr_mc", 3), ("stat_txr_bc", 3),
        ("stat_rx_vld", 2), ("stat_rx_port", 2 * PW), ("stat_rx_drop", 2), ("stat_rx_len", 2 * LEN_W),
        ("stat_rx_mc", 2), ("stat_rx_bc", 2), ("stat_rx_ctl", 2), ("stat_rx_cause", 16), ("stat_rx_oor", 2),
        ("stat_rxd_vld", 1), ("stat_rxd_port", PW), ("stat_rxd_n_runt", 4), ("stat_rxd_n_dis", 4),
        ("stat_rxd_n_lost", 4),
        ("pcs_map_member", P)]


def trace_to_cycles(t, build):
    """A Step 0 trace's pins as dump field values per cycle (validation path)."""
    names = [n for n, _ in dump_fields(build)]
    out = []
    for c in range(t["n"]):
        out.append({n: t["sig"][n][c] for n in names if n in t["sig"]})
    return out


# ---------------------------------------------------------------- dump -> Lean Cyc

def cyc_map(build):
    """(Cyc key, dump field, kind, lanes, width): kind bool / int / lanes."""
    p = build_params(build)
    S, IW, EW = p["NUM_SEG"], p["IN_W"], p["EOP_BYTES_W"]
    return [
        ("txcVld", "txc_vld", "bool"), ("txcPort", "txc_port", "int"), ("txcSegVld", "txc_seg_vld", "int"),
        ("txcSop", "txc_sop", "int"), ("txcEop", "txc_eop", "int"),
        ("txcEopBytes", "txc_eop_bytes", "lanes", S, EW), ("txcFcs", "txc_fcs_ctrl", "lanes", S, 2),
        ("txcData", "txc_data", "lanes", IW, 64), ("txcBp", "txc_bp", "int"),
        ("rxcVld", "rxc_vld", "bool"), ("rxcPort", "rxc_port", "int"), ("rxcSegVld", "rxc_seg_vld", "int"),
        ("rxcSop", "rxc_sop", "int"), ("rxcEop", "rxc_eop", "int"),
        ("rxcEopBytes", "rxc_eop_bytes", "lanes", S, EW), ("rxcData", "rxc_data", "lanes", IW, 64),
        ("rxcEopErr", "rxc_eop_err", "int"), ("rxcCause", "rxc_err_cause", "lanes", S, 8),
        ("ptxReqVld", "ptx_req_vld", "bool"), ("ptxReqPort", "ptx_req_port", "int"),
        ("ptxVld", "ptx_vld", "bool"), ("ptxPort", "ptx_port", "int"),
        ("ptxD", "ptx_d", "lanes", OUT_N, 64), ("ptxC", "ptx_c", "lanes", OUT_N, 8),
        ("prxVld", "prx_vld", "bool"), ("prxPort", "prx_port", "int"),
        ("prxD", "prx_d", "lanes", OUT_N, 64), ("prxC", "prx_c", "lanes", OUT_N, 8),
        ("ramWe", "ram_we", "int"), ("ramWaddr", "ram_waddr", "lanes", IW, AW),
        ("ramWdata", "ram_wdata", "lanes", IW, 64), ("ramRe", "ram_re", "int"),
        ("ramRaddr", "ram_raddr", "lanes", IW, AW), ("ramRdata", "ram_rdata", "lanes", IW, 64),
        ("ramUerr", "ram_uerr", "int"),
        ("txwVld", "stat_txw_vld", "int"), ("txwPort", "stat_txw_port", "lanes", 2, PW),
        ("txwKind", "stat_txw_kind", "lanes", 2, 3), ("txwLen", "stat_txw_len", "lanes", 2, LEN_W),
        ("txwMc", "stat_txw_mc", "int"), ("txwBc", "stat_txw_bc", "int"),
        ("txrVld", "stat_txr_vld", "int"), ("txrPort", "stat_txr_port", "lanes", 3, PW),
        ("txrKind", "stat_txr_kind", "lanes", 3, 2), ("txrLen", "stat_txr_len", "lanes", 3, LEN_W),
        ("txrMc", "stat_txr_mc", "int"), ("txrBc", "stat_txr_bc", "int"),
        ("rxVld", "stat_rx_vld", "int"), ("rxPort", "stat_rx_port", "lanes", 2, PW),
        ("rxDrop", "stat_rx_drop", "int"), ("rxLen", "stat_rx_len", "lanes", 2, LEN_W),
        ("rxMc", "stat_rx_mc", "int"), ("rxBc", "stat_rx_bc", "int"), ("rxCtl", "stat_rx_ctl", "int"),
        ("rxCause", "stat_rx_cause", "lanes", 2, 8), ("rxOor", "stat_rx_oor", "int"),
        ("rxdVld", "stat_rxd_vld", "bool"), ("rxdPort", "stat_rxd_port", "int"),
        ("rxdRunt", "stat_rxd_n_runt", "int"), ("rxdDis", "stat_rxd_n_dis", "int"),
        ("rxdLost", "stat_rxd_n_lost", "int"),
        ("errTxwVld", "err_txw_vld", "bool"), ("errTxwPort", "err_txw_port", "int"),
        ("errTxwCode", "err_txw_code", "int"),
        ("errTxrVld", "err_txr_vld", "int"), ("errTxrPort", "err_txr_port", "lanes", 3, PW),
        ("errTxrCode", "err_txr_code", "lanes", 3, 10), ("errTxrAddr", "err_txr_addr", "lanes", 3, UADDR_W),
        ("errRxVld", "err_rx_vld", "int"), ("errRxPort", "err_rx_port", "lanes", 2, PW),
        ("errRxCode", "err_rx_code", "lanes", 2, 11),
        ("errCoreVld", "err_core_vld", "bool"), ("errCorePort", "err_core_port", "int"),
        ("errCoreCode", "err_core_code", "int")]


def dump_to_scenario(cycles, build):
    """(Cyc dicts, cfg changes [(cycle, {port: PCfgV dict})]) of a dump."""
    cm = cyc_map(build)
    cycs, changes, last = [], [], None
    for c, vals in enumerate(cycles):
        d = {}
        rst_t = not vals.get("rst_txc_n", 1)
        rst_c = not vals.get("rst_core_n", 1)
        if rst_t:
            d["rst"] = True
        for ent in cm:
            key, f, kind = ent[0], ent[1], ent[2]
            v = vals.get(f, 0)
            if kind == "bool":
                d[key] = bool(v)
            elif kind == "int":
                d[key] = v
            else:
                d[key] = lanes(v, ent[3], ent[4])
        cycs.append(d)
        if rst_c != rst_t:
            d["rstCore"] = rst_c
        cfg = {q: cfg_of(vals, q) for q in range(MAX_PORTS)}
        if cfg != last:
            changes.append((c, cfg))
            last = cfg
    return cycs, changes
