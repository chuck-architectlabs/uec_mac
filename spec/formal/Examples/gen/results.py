"""Reading the Grass examples results of every build, for split.py, view.py,
metamorphic.py, check_examples.py, coverage_report.py and card_coverage.py.

The results are run/build/vera2/examples.json for Examples/ (what `grass
examples` and the Grass view's "Build examples" write; while view.py shows a
selection there, the Examples/ result is kept as examples.grass.json), and each
build_matrix.py --keep job's run/build_matrix/<job>/.../run/build/vera2/
examples.json (S16x2-full, the heavy jobs, the other builds). A job's result is
about 1 GB, so files are read one at a time.
"""

import glob
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
FORMAL = os.path.normpath(os.path.join(HERE, "..", ".."))
VERA2 = os.path.join(FORMAL, "run", "build", "vera2")
RESULT = os.path.join(VERA2, "examples.json")
# Examples/'s own result while examples.json shows a view.py selection.
GRASS = os.path.join(VERA2, "examples.grass.json")
# What view.py last wrote to examples.json (size and mtime), to tell a view
# from a fresh `grass examples` result.
VIEW = os.path.join(VERA2, "view.json")


def _stamp(path):
    st = os.stat(path)
    return [st.st_size, st.st_mtime_ns]


def is_view():
    """examples.json holds what view.py last wrote, not a grass result."""
    if not (os.path.exists(VIEW) and os.path.exists(RESULT)):
        return False
    with open(VIEW) as f:
        return json.load(f).get("stamp") == _stamp(RESULT)


def mark_view(names):
    with open(VIEW, "w") as f:
        json.dump(dict(stamp=_stamp(RESULT), traces=names), f)


def examples_result():
    """Examples/'s grass result."""
    if is_view() and os.path.exists(GRASS):
        return GRASS
    return RESULT


def job_results():
    """Each kept build_matrix.py job's result."""
    return sorted(glob.glob(os.path.join(FORMAL, "run", "build_matrix", "*", "*", "spec", "formal",
                                         "run", "build", "vera2", "examples.json")))


def default_results():
    files = [examples_result()] if os.path.exists(examples_result()) else []
    return files + job_results()


def examples(files=None):
    """Every example of every result file, one file in memory at a time."""
    for path in files or default_results():
        with open(path) as f:
            d = json.load(f)
        for e in d["examples"]:
            yield e
        del d


def as_int(v):
    """A Grass value: "64'h1f" -> 31, True -> 1."""
    if isinstance(v, bool):
        return int(v)
    if isinstance(v, int):
        return v
    if isinstance(v, str) and "'" in v:
        w, x = v.split("'", 1)
        base = {"h": 16, "b": 2, "d": 10}[x[0]]
        return int(x[1:].replace("_", ""), base)
    return 0 if v is None else int(v)


def signals(e, names):
    """name -> per-cycle values (ints, or lists of ints) of an example's signals."""
    out = {}
    for r in e["rows"]:
        if r["kind"] == "signal" and r["name"] in names:
            vs = r["values"]
            out[r["name"]] = [[as_int(x) for x in v] if isinstance(v, list) else as_int(v) for v in vs]
    return out


def events(e, name):
    """The non-empty payloads of an exported event, per cycle: [(cycle, payload)]."""
    out = []
    for r in e["rows"]:
        if r["kind"] == "event" and r["name"] == name:
            for cy, v in enumerate(r["values"]):
                for x in (v if isinstance(v, list) else [v]):
                    if isinstance(x, dict):
                        out.append((cy, x))
    return out


def params(e):
    return {p["name"]: p["value"] for p in e["params"]}


def ptx_frames(e):
    """Per port, the frames on IF-PTX (D5): bytes after the /S/ column to the
    byte before /T/."""
    s = signals(e, {"ptx_vld", "ptx_port", "ptx_d", "ptx_c"})
    p = params(e)
    out, cur = {}, {}
    for cy, vld in enumerate(s["ptx_vld"]):
        if not vld:
            continue
        q = s["ptx_port"][cy]
        D, C = s["ptx_d"][cy], s["ptx_c"][cy]
        for j in range(p["OUT_N"]):
            w = p["OUT_N"] - 1 - j
            lanes = [(bool(C[w] >> k & 1), D[w] >> (8 * k) & 0xFF) for k in range(8)]
            if q in cur:
                for ctl, b in lanes:
                    if ctl:
                        out.setdefault(q, []).append(cur.pop(q))
                        break
                    cur[q].append(b)
            elif lanes[0] == (True, 0xFB):
                cur[q] = []
    return out


def rxc_packets(e):
    """Per port, the packets on IF-RXC (D16): (bytes, cause)."""
    s = signals(e, {"rxc_vld", "rxc_port", "rxc_seg_vld", "rxc_sop", "rxc_eop", "rxc_eop_bytes",
                    "rxc_data", "rxc_err_cause"})
    p = params(e)
    ns, sw = p["NUM_SEG"], p["SEG_W"]
    inw = ns * sw
    lsb = False                     # MSB_FIRST only (rev 615)
    out, cur = {}, {}
    for cy, vld in enumerate(s["rxc_vld"]):
        if not vld:
            continue
        q = s["rxc_port"][cy]
        words = s["rxc_data"][cy]
        if lsb:
            beat = b"".join(words[w].to_bytes(8, "little") for w in range(inw))
        else:
            beat = b"".join(words[inw - 1 - w].to_bytes(8, "big") for w in range(inw))
        for ws in range(ns):
            seg = ws if lsb else ns - 1 - ws
            if not s["rxc_seg_vld"][cy] >> seg & 1:
                continue
            data = beat[ws * 8 * sw:(ws + 1) * 8 * sw]
            if s["rxc_sop"][cy] >> seg & 1:
                cur[q] = b""
            if s["rxc_eop"][cy] >> seg & 1:
                data = data[:s["rxc_eop_bytes"][cy][seg] + 1]
                out.setdefault(q, []).append((cur.pop(q, b"") + data, s["rxc_err_cause"][cy][seg]))
            else:
                cur[q] = cur.get(q, b"") + data
    return out
