#!/usr/bin/env python3
"""Lean verdict reuse (release checks message, item 6.1): a boundary dump that is
byte for byte one Lean already judged, under the same model, replay and Grass, is
not judged again; its verdict is reused and marked.

The key of a verdict is the sha256 of

  - the dump (its uncompressed bytes),
  - the Lean section replay.py made of it (the example text Grass judges; this
    adds the run's name and documentation to the key, a stricter condition),
  - the Lean model: the git tree hash of spec/formal (the committed tree when the
    working tree is clean, else the hash of the working tree's content),
  - the replay version: the sha256 of beh/tools/replay.py,
  - the Grass version: the payload `architect-formal grass sdk-path` resolves for
    spec/formal/config.py (grass_version='latest').

A change in any part gives another key, so the run is judged again. Each entry
names where its verdict came from: variant, build and run, the summary it was
judged for, when, and the repo commit (HEAD at judging, with "+dirty" when rtl/
or beh/ had uncommitted changes; for seeded entries the commit that published
the summary).

The store is beh/run/verdicts.json (a local cache, not released). run_all.py
uses it unless --rejudge (entries without a real testbench verdict, status other than passed /
failed, are never reused; `purge` drops them); --recheck PCT --recheck-seed S rejudges a seeded random
PCT % of the reused verdicts and reports any mismatch (the gate's 5 % check).

    python3 beh/tools/verdicts.py context            # the current key parts
    python3 beh/tools/verdicts.py stats
    python3 beh/tools/verdicts.py seed --summary beh/run/summary_txrtl_rxbeh.json --commit 807ee34
"""

import argparse
import fcntl
import gzip
import hashlib
import json
import os
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402

STORE = os.path.join(common.RUN, "verdicts.json")
REPLAY = os.path.join(common.HERE, "replay.py")
MODEL_REL = "spec/formal"


def sha_bytes(b):
    return hashlib.sha256(b).hexdigest()


def sha_file(path):
    """sha256 of a file's content (of the uncompressed bytes for .gz)."""
    h = hashlib.sha256()
    with (gzip.open(path, "rb") if path.endswith(".gz") else open(path, "rb")) as f:
        for blk in iter(lambda: f.read(1 << 20), b""):
            h.update(blk)
    return h.hexdigest()


def _git(*args, env=None):
    return subprocess.run(["git", *args], cwd=common.REPO, capture_output=True, text=True, check=True,
                          env=env).stdout.strip()


def model_tree():
    """(tree hash of spec/formal, commit of its last change or HEAD+dirty, dirty?)."""
    dirty = _git("status", "--porcelain", "--", MODEL_REL) != ""
    if not dirty:
        return _git("rev-parse", f"HEAD:{MODEL_REL}"), _git("log", "-1", "--format=%H", "--", MODEL_REL), False
    with tempfile.TemporaryDirectory() as d:
        env = dict(os.environ, GIT_INDEX_FILE=os.path.join(d, "index"))
        _git("read-tree", "HEAD", env=env)
        _git("add", "-A", "--", MODEL_REL, env=env)
        tree = _git("write-tree", env=env)
        return _git("rev-parse", f"{tree}:{MODEL_REL}"), _git("rev-parse", "HEAD") + "+dirty", True


def grass_version():
    try:
        out = subprocess.run(["architect-formal", "grass", "sdk-path", "config.py"], cwd=common.FORMAL,
                             capture_output=True, text=True, timeout=120)
        line = [ln for ln in out.stdout.strip().splitlines() if ln.strip()]
        if out.returncode == 0 and line:
            p = line[-1].strip().rstrip("/")
            return f"{os.path.basename(os.path.dirname(p))} {os.path.basename(p)}"
    except (OSError, subprocess.TimeoutExpired):
        pass
    return None


_CTX = None


def context():
    """The key parts that do not depend on the run, and the repo commit."""
    global _CTX
    if _CTX is None:
        tree, mcommit, mdirty = model_tree()
        head = _git("rev-parse", "HEAD")
        work_dirty = _git("status", "--porcelain", "--untracked-files=no", "--", "rtl", "beh") != ""
        _CTX = dict(model_tree=tree, model_commit=mcommit, model_dirty=mdirty, replay=sha_file(REPLAY),
                    grass=grass_version(), commit=head + ("+dirty" if work_dirty else ""))
    return _CTX


def key(dump_sha, section_sha, ctx):
    """None when a key part is unknown (then the run is judged and not stored)."""
    parts = [dump_sha, section_sha, ctx.get("model_tree"), ctx.get("replay"), ctx.get("grass")]
    if not all(parts):
        return None
    return sha_bytes(json.dumps(parts).encode())


class Store:
    """beh/run/verdicts.json: {key: entry}; saved under a file lock, merged with
    what other run_all.py processes saved meanwhile."""

    def __init__(self, path=STORE):
        self.path = path
        self.data = self._read()
        self.new = {}

    def _read(self):
        try:
            with open(self.path) as f:
                return json.load(f)
        except (OSError, ValueError):
            return {}

    def get(self, k):
        """The stored entry, if it holds a real verdict (testbench status passed or
        failed); an entry whose testbench did not run (e.g. 'ineligible' after
        "Too many open files") is never reused."""
        e = None if k is None else (self.new.get(k) or self.data.get(k))
        return e if e is not None and real_verdict(e["verdict"]) else None

    def add(self, k, entry):
        if k is not None:
            self.new[k] = entry

    def save(self):
        if not self.new:
            return
        os.makedirs(os.path.dirname(self.path), exist_ok=True)
        with open(self.path + ".lock", "w") as lk:
            fcntl.flock(lk, fcntl.LOCK_EX)
            cur = self._read()
            cur.update(self.new)
            tmp = self.path + ".tmp"
            with open(tmp, "w") as f:
                json.dump(cur, f)
            os.replace(tmp, self.path)
            self.data = cur
            self.new = {}


REAL_TB_STATUS = ("passed", "failed")


def real_verdict(v):
    return v.get("tb_status") in REAL_TB_STATUS


def entry(verdict, dump_sha, section_sha, ctx, variant, build, name, summary, when, commit=None, origin="judged"):
    return dict(verdict=verdict, dump_sha=dump_sha, section_sha=section_sha, model_tree=ctx["model_tree"],
                model_commit=ctx["model_commit"], replay=ctx["replay"], grass=ctx["grass"],
                run=dict(variant=variant, build=build, name=name, summary=summary), when=when,
                commit=commit or ctx["commit"], origin=origin)


def same_verdict(a, b):
    """Two verdicts agree: acceptance, failing clauses, issues, testbench status
    and reasons, length and the model's txStart measurements."""
    f = ("ok", "failing", "issues", "tb_status", "tb_reasons", "length", "tx_starts")
    norm = lambda v: json.loads(json.dumps({k: v.get(k) for k in f}))  # noqa: E731  (tuples -> lists)
    return norm(a) == norm(b)


# ---------------------------------------------------------------- seeding

def _changed_at(rel):
    """UTC 'YYYY-MM-DD HH:MM' of the last commit that touched rel (None when the
    working tree differs from it)."""
    if _git("status", "--porcelain", "--", rel):
        return None
    return _git("log", "-1", "--format=%cd", "--date=format-local:%Y-%m-%d %H:%M", "--", rel)


def seed(summary_path, commit, dry=False):
    """Store the verdicts of an earlier judged summary, for the dumps now in the
    variant's dump directory, when they can stand: the row was judged after the
    last change of replay.py and of spec/formal (both clean now), with the Grass
    version now resolved. The dump hash is that of the dump on disk and the
    section hash that of the section replay.py wrote of it (lean_<variant>/
    <build>/sections). Gives (stored, skipped with reasons)."""
    import run_all
    os.environ.setdefault("TZ", "UTC")
    ctx = context()
    if ctx["model_dirty"]:
        sys.exit("spec/formal has uncommitted changes: nothing can be seeded")
    with open(summary_path) as f:
        s = json.load(f)
    var = s.get("variant") or run_all.variant(s.get("txpack", "beh"), s.get("rxunpack", "beh"))
    cut = max(_changed_at("beh/tools/replay.py") or "9999", _changed_at(MODEL_REL) or "9999")
    dirs = run_all.run_dirs(var)
    st = Store()
    n, skipped = 0, {}
    for r in s["runs"]:
        why = None
        if not r.get("lean"):
            why = "no verdict"
        elif (r.get("when") or "") <= cut:
            why = f"judged before replay.py / spec/formal last changed ({cut})"
        dump = os.path.join(dirs["dump"], r["build"], r["name"] + ".dump.gz")
        sec = os.path.join(dirs["lean"], r["build"], "sections", r["name"] + ".lean.part")
        if not why and not os.path.exists(dump):
            why = "dump missing"
        if not why and not os.path.exists(sec):
            why = "section missing"
        if why:
            skipped[why] = skipped.get(why, 0) + 1
            continue
        ds, ss = sha_file(dump), sha_file(sec)
        k = key(ds, ss, ctx)
        if st.get(k):
            skipped["already stored"] = skipped.get("already stored", 0) + 1
            continue
        st.add(k, entry(r["lean"], ds, ss, ctx, var, r["build"], r["name"],
                        os.path.relpath(summary_path, common.REPO), r.get("when"), commit=commit, origin="seeded"))
        n += 1
    if not dry:
        st.save()
    return n, skipped


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("context")
    sub.add_parser("stats")
    sub.add_parser("purge", help="drop the entries whose testbench status is not a real verdict")
    p = sub.add_parser("seed")
    p.add_argument("--summary", required=True)
    p.add_argument("--commit", required=True, help="the commit that published the summary's verdicts")
    p.add_argument("--dry", action="store_true")
    a = ap.parse_args()
    if a.cmd == "context":
        print(json.dumps(context(), indent=1))
    elif a.cmd == "stats":
        d = Store().data
        by = {}
        for e in d.values():
            k = (e["run"]["variant"], e["run"]["build"], e["origin"], e.get("commit", "")[:12])
            by[k] = by.get(k, 0) + 1
        print(f"{len(d)} verdicts in {os.path.relpath(STORE, common.REPO)}")
        for k, v in sorted(by.items()):
            print(f"  {k}: {v}")
    elif a.cmd == "purge":
        st = Store()
        with open(st.path + ".lock", "w") as lk:
            fcntl.flock(lk, fcntl.LOCK_EX)
            d = st._read()
            bad = {k: e for k, e in d.items() if not real_verdict(e["verdict"])}
            for k in bad:
                del d[k]
            with open(st.path + ".tmp", "w") as f:
                json.dump(d, f)
            os.replace(st.path + ".tmp", st.path)
        for e in bad.values():
            print(f"purged {e['run']['variant']} S{e['run']['build']} {e['run']['name']}: "
                  f"tb_status {e['verdict'].get('tb_status')} ({e['run']['summary']}, {e['when']})")
        print(f"{len(bad)} entries purged")
        n, sk = seed(a.summary, a.commit, a.dry)
        print(f"seeded {n} verdicts from {a.summary}; skipped {sk}")


if __name__ == "__main__":
    t0 = time.time()
    main()
