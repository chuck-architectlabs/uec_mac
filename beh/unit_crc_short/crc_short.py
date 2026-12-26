#!/usr/bin/env python3
"""Pilot A CRC engine on short frames (HANDOFF_pilotB.md "Start here" item 6a; Chuck's request of Dec 26
2026, item 1): frames of 1 to 63 bytes, FCS included, split over two or more beats of their channel, mixed
with good frames (64 bytes or more) on the same channel and on other channels, back to back and with gaps.
Pass: every frame of 64 bytes or more gets the right result and error bit, at its EOP beat + LAT (2) on its
port. A short frame's own result is not judged.

The engine's spec (Pilot A, eth_mac_crc_pilot spec/english/spec.typ) assumes no frame under 64 bytes (A3)
and leaves every output after one undefined; this test asks whether the RTL still serves the good frames.

usage:
  crc_short.py gen   --out STIM [--seed S] [--cal IN-1|IN-8|IN-MIX|random] [--cycles N] [--mode split|any|none]
                     [--directed]            (writes STIM.txt for tb_crc.sv and STIM.json, the frame list)
  crc_short.py check --stim STIM --out OUT.txt [--report R.json]

Bus conventions (Pilot A spec): byte b of a beat is in_data[8b+7:8b], byte 127 first on the wire; word k is
bytes 127-8k .. 120-8k; every SOP on the first byte of a word; after an EOP the rest of its word is invalid;
inside a frame at most one invalid run per beat, exactly one word (a hole); idle beats anywhere; in_ch from
a periodic 8-slot calendar; one result per frame at EOP beat + 2, two ports, port 0 for the ending with the
higher byte index (D8). Frames are generated in these rules except their length, so a frame under 64
bytes is the only departure. A frame split over beats has its first piece in whole words at the end of
one beat (its SOP word is the first of them) and the rest from word 0 of the channel's next beat, with idle
beats of the channel or other channels' beats between: so a split frame has at least 9 bytes (1 to 8 bytes
fit in one word, which cannot be split), and no split frame under 64 bytes has a third non-idle beat.

Modes: split (every short frame 9..63 bytes, forced across two or more beats), none (no short frame: the
control run), any (short frames 1..63 bytes placed like good frames, split or not; then a beat can end 3
or more frames, more than the engine's 2 ports: not part of the requested test, not in run.sh).
--directed: channel 0 runs an exhaustive sweep (every short length 9..63, every split m words, every EOP
position r of the good frame before it, back to back or one word apart, then a good frame back to back or
one word later), other channels random traffic of the mode.
"""
import argparse
import json
import random
import zlib

NCH = 8
LAT = 2
CALS = {"IN-1": [0] * 8, "IN-8": list(range(8)), "IN-MIX": [0, 0, 1, 2, 0, 0, 1, 3]}


def fcs_bytes(k):
    return zlib.crc32(bytes(k)).to_bytes(4, "little")


class Frame:
    def __init__(self, fid, ch, n, rng, good_fcs=True, split_m=None, gap=0, kind="good"):
        self.fid, self.ch, self.n, self.kind = fid, ch, n, kind
        self.split_m, self.gap = split_m, gap
        k = [rng.randrange(256) for _ in range(max(n - 4, 0))]
        if n >= 4:
            f = list(fcs_bytes(k))
            if not good_fcs:
                b = rng.randrange(32)
                f[b // 8] ^= 1 << (b % 8)
            self.data = k + f
        else:
            self.data = [rng.randrange(256) for _ in range(n)]
        self.good_fcs = good_fcs
        self.off = 0
        self.started = False
        self.te = None          # EOP cycle
        self.eop_b = None       # EOP byte index
        self.beats = 0          # non-idle beats holding its bytes
        self.idle_between = 0

    def expect(self):
        k, f = bytes(self.data[:-4]), int.from_bytes(bytes(self.data[-4:]), "little")
        c = zlib.crc32(k)
        return c, int(c != f)


BREAK = "BREAK"


class Chan:
    """One channel's stream: frames from a source, packed beat by beat in the bus rules."""

    def __init__(self, ch, src, rng, p_hole=0.15, p_idle=0.03):
        self.ch, self.src, self.rng = ch, src, rng
        self.cur = None
        self.p_hole, self.p_idle = p_hole, p_idle
        self.done = False

    def next_frame(self):
        try:
            return next(self.src)
        except StopIteration:
            self.done = True
            return None

    def beat(self, t, endings):
        """Entries for byte 127 .. 0: (data, valid, sop, eop); endings gets (byte, frame) per EOP."""
        ent = [(0, 0, 0, 0)] * 128
        in_split = self.cur is not None and self.cur.started and self.cur.split_m
        if self.rng.random() < (0.3 if in_split else self.p_idle):
            if self.cur is not None and self.cur.started:
                self.cur.idle_between += 1
            return ent
        hole_used = False
        touched = {}
        w = 0
        broke = False
        while w < 16:
            if self.cur is None:
                if self.done or broke:
                    w += 1
                    continue
                f = self.next_frame()
                if f is None:
                    w += 1
                    continue
                if f == BREAK:
                    broke = True       # rest of this beat invalid; the next frame starts at word 0
                    continue
                self.cur = f
            f = self.cur
            if not f.started:
                if f.split_m:
                    sw = 16 - f.split_m
                    if w != sw:
                        w += 1          # gap word (the split frame's first piece is the beat's last m words)
                        continue
                elif f.gap > 0:
                    f.gap -= 1
                    w += 1
                    continue
                f.started = True
            elif not hole_used and f.off > 0 and self.rng.random() < self.p_hole:
                hole_used = True        # one whole invalid word inside the frame (A5)
                w += 1
                continue
            touched[f.fid] = f
            for j in range(8):
                b = 127 - (8 * w + j)
                if f.off >= f.n:
                    break
                sop = int(f.off == 0)
                eop = int(f.off == f.n - 1)
                ent[127 - b] = (f.data[f.off], 1, sop, eop)
                f.off += 1
                if eop:
                    f.te, f.eop_b = t, b
                    endings.append((b, f))
                    self.cur = None
                    break
            w += 1
        for f in touched.values():
            f.beats += 1
        return ent


def good_len(rng):
    r = rng.random()
    if r < 0.35:
        return rng.randint(64, 72)
    if r < 0.5:
        return rng.randint(127, 137)
    if r < 0.9:
        return rng.randint(64, 400)
    return rng.choice([1518, 2000, 4096, rng.randint(400, 3000)])


def random_source(ch, rng, mode, ids, frames):
    while True:
        short = mode != "none" and rng.random() < 0.35
        gap = 0 if rng.random() < 0.5 else rng.randint(1, 20)
        good_fcs = rng.random() < 0.75
        if short and mode == "split":
            n = rng.randint(9, 63)
            f = Frame(next(ids), ch, n, rng, good_fcs, split_m=rng.randint(1, (n - 1) // 8), kind="short")
        elif short:
            n = rng.randint(1, 63)
            f = Frame(next(ids), ch, n, rng, good_fcs, gap=gap, kind="short")
        else:
            f = Frame(next(ids), ch, good_len(rng), rng, good_fcs, gap=gap)
        frames.append(f)
        yield f


def directed_source(ch, rng, ids, frames):
    """Every short length n = 9..63, every split m (8m < n), every EOP offset r = 0..7 of the good frame
    before it, back to back or one word before the short frame, then a good frame back to back or a word
    later; FCS of the good frames right or wrong."""
    for n in range(9, 64):
        for m in range(1, (n - 1) // 8 + 1):
            for r in range(8):
                for gap_before in (0, 1):
                    for gap_after in (0, 1):
                        g1 = 8 * (16 - m - gap_before) - r
                        if g1 < 64:
                            continue
                        yield BREAK
                        for f in (Frame(next(ids), ch, g1, rng, rng.random() < 0.7),
                                  Frame(next(ids), ch, n, rng, rng.random() < 0.5, split_m=m, kind="short"),
                                  Frame(next(ids), ch, rng.choice([64, 65, 66, 67, 68, 71, 72, rng.randint(73, 200)]),
                                        rng, rng.random() < 0.7, gap=gap_after)):
                            frames.append(f)
                            yield f


def validate(rows, cal):
    """The bus rules of the Pilot A spec (A1-A5, D3) on the generated beats, except the 64-byte minimum:
    returns the frame lengths per channel in order. Raises on any other violation."""
    open_ = [False] * NCH
    ln = [0] * NCH
    lens = [[] for _ in range(NCH)]
    for t, (r, ch, v, s, e, d) in enumerate(rows):
        if r == "00":
            open_ = [False] * NCH
            continue
        if t >= 8 and ch != rows[t - 8][1] and rows[t - 8][0] != "00":
            raise SystemExit(f"validate: cycle {t}: calendar not periodic")
        runs, inrun, run_start = [], False, None
        skip_to_word_end = False
        for b in range(127, -1, -1):
            vb, sb, eb = v >> b & 1, s >> b & 1, e >> b & 1
            if (sb or eb) and not vb:
                raise SystemExit(f"validate: cycle {t} byte {b}: sop/eop on an invalid byte (A1)")
            if skip_to_word_end:
                if vb:
                    raise SystemExit(f"validate: cycle {t} byte {b}: valid byte after an EOP in its word (A3)")
                if b % 8 == 0:
                    skip_to_word_end = False
                continue
            if not open_[ch]:
                if vb and not sb:
                    raise SystemExit(f"validate: cycle {t} byte {b}: valid byte outside a frame (A3)")
                if sb:
                    if b % 8 != 7:
                        raise SystemExit(f"validate: cycle {t} byte {b}: SOP not on a word's first byte (A3)")
                    open_[ch], ln[ch] = True, 0
            if open_[ch]:
                if vb:
                    if sb and ln[ch] > 0:
                        raise SystemExit(f"validate: cycle {t} byte {b}: SOP inside a frame (A3)")
                    if inrun:
                        runs.append((run_start, b + 1))
                        inrun = False
                    ln[ch] += 1
                    if eb:
                        open_[ch] = False
                        lens[ch].append(ln[ch])
                        skip_to_word_end = b % 8 != 0
                elif not inrun:
                    inrun, run_start = True, b
        if inrun and open_[ch] and v != 0:
            runs.append((run_start, 0))      # a hole at the end of the beat (frame continues)
        if v == 0:
            continue                          # idle beat
        if len(runs) > 1:
            raise SystemExit(f"validate: cycle {t}: {len(runs)} invalid runs inside frames (A5)")
        for hi, lo in runs:
            if not (hi % 8 == 7 and hi - lo == 7):
                raise SystemExit(f"validate: cycle {t}: invalid run {hi}..{lo} inside a frame is not one word (A5)")
    return lens


def gen(a):
    rng = random.Random(a.seed)
    if a.cal == "random":
        cal = [rng.randrange(NCH) for _ in range(8)]
    else:
        cal = CALS[a.cal]
    ids = iter(range(10 ** 9))
    frames = []
    chans = []
    for c in range(NCH):
        if a.directed and c == 0:
            src = directed_source(c, rng, ids, frames)
        else:
            src = random_source(c, rng, a.mode, ids, frames)
        chans.append(Chan(c, src, random.Random(rng.random())))
    rows = []
    beats = []
    t = 0
    rows.append(("00", 0, 0, 0, 0, 0))     # A6: every channel in reset in the first cycle
    beats.append([])
    t = 1
    stop_new = None
    while True:
        ch = cal[t % 8]
        endings = []
        cobj = chans[ch]
        if stop_new is not None and t >= stop_new:
            cobj.done = True           # no new frame; open ones finish
        ent = cobj.beat(t, endings)
        v = s = e = d = 0
        for i, (db, vb, sb, eb) in enumerate(ent):
            b = 127 - i
            d |= db << (8 * b)
            v |= vb << b
            s |= sb << b
            e |= eb << b
        rows.append(("ff", ch, v, s, e, d))
        beats.append(endings)
        t += 1
        if a.directed:
            if stop_new is None and chans[0].done:
                stop_new = t
        elif stop_new is None and t >= a.cycles:
            stop_new = t
        if stop_new is not None and all(c.cur is None for c in chans) and t > stop_new + 8:
            break
        if t > a.cycles * 50 + 10 ** 6:
            raise SystemExit("gen: runaway")
    for _ in range(8):                      # A7: results out
        rows.append(("ff", cal[t % 8], 0, 0, 0, 0))
        beats.append([])
        t += 1
    lens = validate(rows, cal)
    with open(a.out + ".txt", "w") as fo:
        for r_, c, v, s, e, d in rows:
            fo.write(f"{r_} {c:x} {v:032x} {s:032x} {e:032x} {d:0256x}\n")
    ends = []
    for tt, en in enumerate(beats):
        for port, (b, f) in enumerate(sorted(en, key=lambda x: -x[0])):
            crc, err = f.expect() if f.n >= 4 else (None, None)
            ends.append(dict(t=tt, port=port, byte=b, fid=f.fid, ch=f.ch, n=f.n, kind=f.kind,
                             split_m=f.split_m, beats=f.beats, idle_between=f.idle_between,
                             crc=crc, err=err, nends=len(en)))
    meta = dict(seed=a.seed, cal=cal, cal_name=a.cal, mode=a.mode, directed=a.directed, cycles=t,
                in_ch=[r_[1] for r_ in rows], ends=ends)
    with open(a.out + ".json", "w") as fo:
        json.dump(meta, fo)
    ng = sum(1 for x in ends if x["n"] >= 64)
    ns = sum(1 for x in ends if x["n"] < 64)
    nsplit = sum(1 for x in ends if x["n"] < 64 and x["beats"] >= 2)
    print(f"gen: {t} cycles, cal {cal}, {ng} good frames, {ns} short ({nsplit} over 2+ beats)")


def check(a):
    meta = json.load(open(a.stim + ".json"))
    out = {}
    for ln in open(a.out):
        p = ln.split()
        if len(p) != 5:
            continue
        u = int(p[0])
        out[u] = (int(p[1], 16), int(p[2], 16), int(p[3], 16), int(p[4], 16))
    in_ch = meta["in_ch"]
    fails, port_moves, extra = [], [], []
    ok = 0
    byslot = {}
    for x in meta["ends"]:
        byslot.setdefault(x["t"], []).append(x)
    ch_bad = [u for u in range(LAT, meta["cycles"]) if u in out and out[u][0] != in_ch[u - LAT]]
    for x in meta["ends"]:
        if x["n"] < 64:
            continue
        u = x["t"] + LAT
        o = out.get(u)
        exp = (x["crc"], x["err"])
        got = None
        if o:
            och, ov, ocrc, oerr = o
            for p in (0, 1) if x["port"] > 1 else (x["port"], 1 - x["port"]):
                if ov >> p & 1:
                    g = ((ocrc >> (32 * p)) & 0xffffffff, oerr >> p & 1)
                    if g == exp and och == x["ch"]:
                        got = p
                        break
        if got == x["port"]:
            ok += 1
        elif got is not None:
            port_moves.append(x)
        else:
            fx = dict(x)
            if o:
                fx["got"] = dict(out_ch=o[0], out_valid=o[1], crc0=o[2] & 0xffffffff, crc1=o[2] >> 32,
                                 err=o[3])
            fails.append(fx)
    for u, (och, ov, ocrc, oerr) in out.items():
        for p in (0, 1):
            if ov >> p & 1:
                slot = [x for x in byslot.get(u - LAT, []) if x["port"] == p]
                if not slot:
                    extra.append(dict(u=u, port=p))
    good = [x for x in meta["ends"] if x["n"] >= 64]
    shorts = [x for x in meta["ends"] if x["n"] < 64]
    res = dict(stim=a.stim, cal=meta["cal_name"], mode=meta["mode"], directed=meta["directed"],
               cycles=meta["cycles"], good=len(good), good_ok=ok, good_fail=len(fails),
               good_port_moved=len(port_moves), extra_results=len(extra), out_ch_bad=len(ch_bad),
               shorts=len(shorts), shorts_split=sum(1 for x in shorts if x["beats"] >= 2),
               shorts_idle_between=sum(1 for x in shorts if x["idle_between"] > 0),
               short_lengths=sorted({x["n"] for x in shorts}),
               two_endings_with_short=sum(1 for x in meta["ends"] if x["nends"] == 2 and x["n"] < 64),
               first_fails=fails[:10], first_port_moves=port_moves[:5], first_extra=extra[:5],
               verdict="PASS" if not fails and not port_moves and not extra and not ch_bad else "FAIL")
    if a.report:
        with open(a.report, "w") as fo:
            json.dump(res, fo, indent=1)
    print(f"{res['verdict']}: {a.stim}: {ok}/{len(good)} good frames right; {len(fails)} wrong or missing, "
          f"{len(port_moves)} on the other port, {len(extra)} extra results, {len(ch_bad)} out_ch errors; "
          f"{len(shorts)} short frames ({res['shorts_split']} over 2+ beats, {res['shorts_idle_between']} "
          f"with idle beats between, {res['two_endings_with_short']} sharing a beat with a good ending)")
    return res


def main():
    ap = argparse.ArgumentParser()
    sp = ap.add_subparsers(dest="cmd", required=True)
    g = sp.add_parser("gen")
    g.add_argument("--out", required=True)
    g.add_argument("--seed", type=int, default=1)
    g.add_argument("--cal", default="IN-1")
    g.add_argument("--cycles", type=int, default=20000)
    g.add_argument("--mode", default="split", choices=["split", "any", "none"])
    g.add_argument("--directed", action="store_true")
    c = sp.add_parser("check")
    c.add_argument("--stim", required=True)
    c.add_argument("--out", required=True)
    c.add_argument("--report")
    a = ap.parse_args()
    if a.cmd == "gen":
        gen(a)
    else:
        check(a)


if __name__ == "__main__":
    main()
