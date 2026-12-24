"""Multi-port scenarios for Step 0 traces, on the behavioral MAC of mac.py.

A scenario is a port map run on both calendars with a configuration timeline,
per-port client items under a client policy, per-port IF-PRX streams in parts,
and an event-driven configuration schedule. Everything the MAC answers comes
from mac.py's run_tx and run_rx, which follow only the spec's boundary
semantics; this module drives their inputs as a testbench would:

- client policies (A2): greedy, reactive to txc_bp with reaction time R (send
  a beat in cycle c iff txc_bp[q] was 0 in cycle c - R), paced (a token bucket
  that also obeys txc_bp with R), or ignore_bp (card 12 and card 22's
  per-port overflow traces, A2 broken: a client that ignores txc_bp also takes
  the bus, its beats back to back every cycle while it has any). txc_bp is
  the MAC's (REQ-PCK-006, from the occupancy, D_BP = 2 at most); the client
  reacts to it, so a scenario runs until its beats and txc_bp agree;
- items per port: beats (NUM_SEG wire segments), ("PAUSE", k) (no beat for
  the port in the k cycles after the beat before it), ("WAIT", id) (hold the
  port until configuration change id has been applied) and ("BP", "ignore") /
  ("BP", "obey") (the client ignores txc_bp from there on, breaking A2 on
  purpose, or obeys it again);
- the configuration schedule: changes at a cycle, when a port has drained
  (A8: the client has sent every beat before its WAIT, the region is empty,
  the last frame has ended on IF-PTX, and the last packet has left IF-RXC), when
  a port's beats before a WAIT are sent, or some cycles after another change;
  each with the calendar slots it moves (A4: only the slots of the ports being
  changed change; an unowned slot carries no request, and on IF-PRX it names
  an id outside the port map, with prx_vld = 0; spec <sig-prx-port>);
- IF-PRX streams: per port, parts of columns, each starting at the port's
  first valid slot at or after a cycle or a configuration change, and owned
  slots left invalid between frames (A5); run_rx keeps A5's rate rule;
- port ids every cycle: ptx_req_port names the calendar slot (an unused id on
  an unowned slot, with no request; no request for a port enabled in neither
  direction), prx_port too, and the MAC's ptx_port and rxc_port follow them.

Nothing here imitates tx_pack or rx_unpack internals (no TXDESC records, no
RXDESC handout or carry).
"""

import mac
from mac import (IDLE_COL, IN_W, MAX_PORTS, NUM_SEG, OUT_N, Pins, free_id, run_rx, run_tx)

PCFG_KEYS = ("enTx", "enRx", "rst", "speed", "base", "size", "thres", "xoff", "xon", "maxLen",
             "macSa", "promisc", "mcRxEn", "mcVld", "mcAddr", "addrCheckEn", "dropBadSfd", "dropCtl",
             "inMap")


def pcfg(**kw):
    """One port's Lean PCfgV fields (Examples/Support.lean), defaults filled."""
    c = dict(mac.PCFG_DEFAULTS)
    c.update(kw)
    return c


class Scen:
    """One multi-port scenario. cal0: the MAX_PORTS-slot calendar of both
    directions (owner per slot, None for free); cfg0: port -> pcfg dict."""

    def __init__(self, n, cal0, cfg0, R=0):
        self.n = n
        self.cal0 = list(cal0)
        self.cfg0 = {q: pcfg(**c) for q, c in cfg0.items()}
        self.R = R
        self.items = {}           # port -> list of items
        self.policy = {}          # port -> dict(kind, R, rate)
        self.start = {}           # port -> first cycle its client may send
        self.priority = []        # ports served first by the arbiter (card 29)
        self.rx = {}              # port -> [(when, columns)], when a cycle or a change id
        self.rx_inv = {}          # port -> owned-slot indices (from the first) left invalid
        self.changes = []         # dict(id, when, set, slots=None, owner=None, unowned=None)
        self.knobs = {}           # run_tx knobs (uerr, cut, hold, ...)
        self.rx_knobs = {}        # run_rx knobs (rule3_own, hold_seg, late_entry, ...)
        self.rx_info = {}
        self.overflow = False     # A2 may be broken (card 12)
        self.no_union = False     # no union-of-txc_bp fallback (run raises when nothing settles)
        self.skip = set()         # request cycles the PCS skips (alignment-marker gaps, REQ-TOP-017)
        self.addr = None          # port -> RX fields; None: from the cfg timeline (rx_fields)
        self.notes = []
        # results
        self.pins = None
        self.at = {}              # change id -> cycle
        self.sent = {}            # (port, item index) -> cycle of the beat
        self.info = {}

    # ------------------------------------------------------------ inputs

    def client(self, q, items, kind="greedy", R=None, rate=None, start=0):
        self.items[q] = list(items)
        self.policy[q] = dict(kind=kind, R=self.R if R is None else R, rate=rate)
        self.start[q] = start

    def stream(self, q, cols, when=0):
        self.rx.setdefault(q, []).append((when, list(cols)))

    def change(self, cid, when, set_, slots=None, owner=None, unowned=None):
        """when: an int cycle, ("drained", port, margin), ("beats_sent", port,
        margin), ("after", id, cycles) or ("after_all", [ids], cycles).
        set_: port -> fields. slots: calendar slots given to owner (None:
        unowned, naming id `unowned` on IF-PRX)."""
        self.changes.append(dict(id=cid, when=when, set=set_, slots=slots, owner=owner, unowned=unowned))

    # ------------------------------------------------------------ timelines

    def timelines(self):
        """Configuration and calendar timelines from the resolved changes:
        [(cycle, {port: pcfg})], [(cycle, calendar, {slot: unowned id})]."""
        cfg, cal, un = {q: dict(c) for q, c in self.cfg0.items()}, list(self.cal0), {}
        ctl, caltl = [(0, {q: dict(c) for q, c in cfg.items()})], [(0, list(cal), dict(un))]
        for ch in sorted((c for c in self.changes if c["id"] in self.at), key=lambda c: self.at[c["id"]]):
            cy = self.at[ch["id"]]
            for q, f in ch["set"].items():
                cfg.setdefault(q, pcfg()).update(f)
            ctl.append((cy, {q: dict(c) for q, c in cfg.items()}))
            if ch["slots"] is not None:
                for s in ch["slots"]:
                    cal[s] = ch["owner"]
                    if ch["owner"] is None and ch["unowned"] is not None:
                        un[s] = ch["unowned"]
                    else:
                        un.pop(s, None)
                caltl.append((cy, list(cal), dict(un)))
        self.ctl, self.caltl = ctl, caltl

    def cfg_at(self, cy):
        return [m for c0, m in self.ctl if c0 <= cy][-1]

    def cal_at(self, cy):
        return [(cal, un) for c0, cal, un in self.caltl if c0 <= cy][-1]

    def ports(self):
        out = set(self.cfg0)
        for ch in self.changes:
            out |= set(ch["set"])
        return sorted(out)

    def en_tx(self, q, cy):
        return self.cfg_at(cy).get(q, {}).get("enTx", False)

    def en_rx(self, q, cy):
        return self.cfg_at(cy).get(q, {}).get("enRx", False)

    def map_at(self, cy):
        """The port map at cycle cy (spec <conv-port-map>): the calendar's owners, with
        their cfg_port_speed. A port of the map owns its slots whatever its
        enables; the map changes only with the calendar, for ports disabled in
        both directions (A8, A4)."""
        cal, _ = self.cal_at(cy)
        m = self.cfg_at(cy)
        return {q: m.get(q, pcfg())["speed"] for q in cal if q is not None}

    def slot(self, cy):
        """(owner or None, prx_port) of cycle cy's slot: on a slot no map port
        owns, an id outside the map."""
        cal, un = self.cal_at(cy)
        s = cy % MAX_PORTS
        q = cal[s]
        if q is not None:
            return q, q
        return None, un.get(s, free_id(self.map_at(cy), s))

    # ------------------------------------------------------------ client

    def schedule(self, bp):
        """Beats per cycle from the client items and policies, given txc_bp."""
        beats, self.sent = {}, {}
        pos = {q: 0 for q in self.items}
        last = {q: -1 for q in self.items}
        pause = {q: -1 for q in self.items}
        ignore = {q: self.policy[q]["kind"] == "ignore_bp" for q in self.items}
        credit = {q: 0.0 for q in self.items}
        rr = 0
        order = sorted(self.items)
        for c in range(self.n):
            elig = []
            for q in order:
                it = self.items[q]
                pol = self.policy[q]
                if pol["kind"] == "paced":
                    credit[q] = min(credit[q] + pol["rate"], IN_W + pol["rate"])
                while pos[q] < len(it) and isinstance(it[pos[q]], tuple):
                    m = it[pos[q]]
                    if m[0] == "WAIT":
                        if m[1] not in self.at or c < self.at[m[1]]:
                            break
                    elif m[0] == "PAUSE":
                        pause[q] = last[q] + m[1]
                    elif m[0] == "BP":
                        ignore[q] = m[1] == "ignore"
                    pos[q] += 1
                if pos[q] >= len(it) or isinstance(it[pos[q]], tuple):
                    continue
                if c < self.start.get(q, 0) or c <= pause[q]:
                    continue
                if not ignore[q] and c - pol["R"] >= 0 and bp.get(c - pol["R"], 0) >> q & 1:
                    continue
                if pol["kind"] == "paced":
                    words = sum(-(-len(s[2]) // 8) for s in it[pos[q]] if s is not None)
                    if credit[q] < words:
                        continue
                elig.append(q)
            if not elig:
                continue
            # A client ignoring txc_bp (A2 broken on purpose) takes the bus: its
            # beats go back to back, every cycle, so its region overflows
            # whatever the MAC reads (spec <card-12>, E4).
            first = ([q for q in elig if ignore[q]] or [q for q in elig if q in self.priority]
                     or elig)
            k = min(range(len(first)), key=lambda i: (order.index(first[i]) - rr) % len(order))
            q = first[k]
            rr = (order.index(q) + 1) % len(order)
            beat = self.items[q][pos[q]]
            if self.policy[q]["kind"] == "paced":
                credit[q] -= sum(-(-len(s[2]) // 8) for s in beat if s is not None)
            beats[c] = (q, beat)
            self.sent[(q, pos[q])] = c
            last[q] = c
            pos[q] += 1
        self.unsent = {q: len([x for x in it[pos[q]:] if not isinstance(x, tuple)])
                       for q, it in self.items.items()}
        return beats

    # ------------------------------------------------------------ RX streams

    def valid_slots(self, q):
        """Cycles of port q's valid IF-PRX slots, and the invalid ones."""
        own = [cy for cy in range(self.n) if self.slot(cy)[0] == q]
        inv = {own[i] for i in self.rx_inv.get(q, ()) if i < len(own)}
        return [cy for cy in own if cy not in inv], inv

    def rx_columns(self, q, valid):
        cols = []
        for when, part in self.rx.get(q, []):
            c0 = when if isinstance(when, int) else self.at.get(when)
            if c0 is None:
                break                         # its change is not placed yet
            idx = next((i for i, cy in enumerate(valid) if cy >= c0), len(valid))
            have = -(-len(cols) // OUT_N)
            cols += [IDLE_COL] * (max(idx, have) * OUT_N - len(cols))
            cols += part
        return cols

    # ------------------------------------------------------------ running

    def tx_cfgs(self):
        out = {}
        for q in self.ports():
            eps, prev = [], None
            for c0, m in self.ctl:
                c = m.get(q, pcfg())
                e = dict(base=c["base"], size=max(c["size"], 1), thres=c["thres"], maxLen=c["maxLen"],
                         xoff=c["xoff"] or 1 << 20, xon=c["xon"])
                if e != prev:
                    eps.append((c0, e))
                    prev = e
            out[q] = dict(epochs=eps)
        return out

    def once(self, bp):
        self.timelines()
        n = self.n
        beats = self.schedule(bp)
        pins = Pins(n)
        reqs, tslots = {}, {}
        for t in range(n):
            q, idn = self.slot(t)
            tslots[t] = idn
            if q is not None and t not in self.skip and t < n - mac.RTN:
                reqs[t] = q
        info = {}
        st = run_tx(pins, self.tx_cfgs(), beats, reqs, en_tx=self.en_tx, en_rx=self.en_rx, bp=True,
                    overflow=self.overflow, info=info, slots=tslots, **self.knobs)
        slots, invalid, streams = {}, set(), {}
        rx_ports = [q for q in self.ports() if any(self.slot(cy)[0] == q for cy in range(n))]
        for cy in range(n):
            o, prx = self.slot(cy)
            slots[cy] = prx
            if o is None:
                invalid.add(cy)
        for q in rx_ports:
            valid, inv = self.valid_slots(q)
            invalid |= inv
            streams[q] = self.rx_columns(q, valid)
        maxlen = {q: self.cfg_at(0).get(q, pcfg())["maxLen"] for q in rx_ports}
        for q in rx_ports:          # cfg_max_pkt_bytes when the port is enabled in RX
            for c0, m in self.ctl:
                if m.get(q, {}).get("enRx"):
                    maxlen[q] = m[q]["maxLen"]
        self.rx_info = {}
        frames = run_rx(pins, slots, set(rx_ports), streams, self.en_rx, maxlen=maxlen,
                        invalid=invalid, addr=self.addr if self.addr is not None else self.rx_fields(rx_ports),
                        speed=lambda q, cy: self.cfg_at(cy).get(q, pcfg())["speed"],
                        info=self.rx_info, **self.rx_knobs)
        return pins, st, frames, info, beats

    def rx_fields(self, ports):
        """Each RX port's fields at each cycle, from the cfg timeline: the
        address check fields and cfg_addr_check_en, cfg_drop_bad_sfd and
        cfg_drop_ctl (per-port RX cfg, spec <cfg-addr-check-en>,
        <cfg-drop-bad-sfd>, <cfg-drop-ctl>)."""
        def at(q):
            def f(cy):
                c = self.cfg_at(cy).get(q, pcfg())
                return dict(macSa=c["macSa"], promisc=c["promisc"], mcRxEn=c["mcRxEn"],
                            mcList=c["mcAddr"][:bin(c["mcVld"]).count("1")], addrCheckEn=c["addrCheckEn"],
                            dropBadSfd=c["dropBadSfd"], dropCtl=c["dropCtl"])
            return f
        return {q: at(q) for q in ports}

    def drained(self, pins, q, upto, before):
        """The first cycle at which port q has drained in both directions (A8)
        for its items before item index upto, looking at activity before cycle
        `before` (the later traffic of the port starts after it)."""
        last_beat = max([c for (p, i), c in self.sent.items() if p == q and i < upto], default=-1)
        occ = self.info["occ"].get(q, [])
        cy = last_beat + 1
        for c in range(len(occ)):
            if c < before and occ[c] != 0:
                cy = max(cy, c + 1)
        def framing(D, C):
            return D and any(c != 0xFF or w != 0x0707070707070707 for w, c in zip(D, C))
        for c, d in enumerate(pins.cyc):
            if c >= before:
                break
            if d.get("ptxVld") and d.get("ptxPort", 0) == q and framing(d["ptxD"], d["ptxC"]):
                cy = max(cy, c + 1)           # a frame column of the port
            if d.get("rxcVld") and d.get("rxcPort", 0) == q and d.get("rxcSegVld"):
                cy = max(cy, c + 1)
            if d.get("prxVld") and d.get("prxPort", 0) == q and framing(d.get("prxD"), d.get("prxC")):
                cy = max(cy, c + 1)
        return cy

    def resolve(self, pins):
        """Place the changes whose events the run shows."""
        at = {}
        for ch in self.changes:
            w = ch["when"]
            if isinstance(w, int):
                at[ch["id"]] = w
        for _ in range(len(self.changes) + 1):
            for ch in self.changes:
                w = ch["when"]
                if ch["id"] in at or isinstance(w, int):
                    continue
                if w[0] == "after" and w[1] in at:
                    at[ch["id"]] = at[w[1]] + w[2]
                elif w[0] == "after_all" and all(x in at for x in w[1]):
                    at[ch["id"]] = max(at[x] for x in w[1]) + w[2]
                elif w[0] in ("drained", "beats_sent"):
                    q, margin = w[1], w[2]
                    it = self.items.get(q, [])
                    upto = next((i for i, x in enumerate(it) if isinstance(x, tuple) and x[0] == "WAIT"),
                                len(it))
                    if any((q, i) not in self.sent for i, x in enumerate(it[:upto]) if not isinstance(x, tuple)):
                        continue
                    if w[0] == "beats_sent":
                        at[ch["id"]] = max([c for (p, i), c in self.sent.items() if p == q and i < upto],
                                           default=0) + margin
                    else:
                        # The port's later traffic starts after this change's
                        # last placement, so activity before it is the drain.
                        before = self.at.get(ch["id"], self.n)
                        at[ch["id"]] = self.drained(pins, q, upto, before) + margin
        return at

    def run(self, max_iter=60, grow=True, need_done=True):
        """Run until txc_bp and the configuration schedule agree with the
        client; grow the trace until it drains. Gives pins, tx state, frames."""
        for _attempt in range(8):
            bp, self.at = {}, {}
            seen = []
            for _ in range(max_iter):
                pins, st, frames, info, beats = self.once(bp)
                self.info = info
                nbp = {c: d["txcBp"] for c, d in enumerate(pins.cyc) if d.get("txcBp")}
                nat = self.resolve(pins)
                if nbp == bp and nat == self.at:
                    break
                if nat == self.at and nbp in seen and not self.no_union:
                    # txc_bp and the client alternate between states: the
                    # client reacts to the union of their txc_bp (it stops
                    # whenever any says stop; A2 lets a client stop at any
                    # time, and judges only that its beats fit).
                    cyc = seen[seen.index(nbp):] + [bp]
                    u = {}
                    for x in cyc:
                        for c, v in x.items():
                            u[c] = u.get(c, 0) | v
                    pins, st, frames, info, beats = self.once(u)
                    self.info = info
                    if self.resolve(pins) == self.at:
                        self.bp_union = True
                        break
                seen.append(bp)
                bp, self.at = nbp, nat
            else:
                if self.no_union:
                    raise RuntimeError("client and txc_bp do not settle")
                # No fixed point: the client reacts to the union of every
                # txc_bp seen (it stops whenever any run said stop; A2 lets a
                # client stop at any time and judges only that its beats fit).
                u = {}
                for x in seen + [bp]:
                    for c, v in x.items():
                        u[c] = u.get(c, 0) | v
                for _ in range(4):
                    pins, st, frames, info, beats = self.once(u)
                    self.info = info
                    nat = self.resolve(pins)
                    if nat == self.at:
                        break
                    self.at = nat
                else:
                    raise RuntimeError("client and txc_bp do not settle")
                self.bp_union = True
            last = max((c for c, d in enumerate(pins.cyc) if busy(d)), default=0)
            done = not any(self.unsent.values()) and len(self.at) == len(self.changes)
            if not need_done or (done and last < self.n - 8):
                break
            if not grow:
                raise RuntimeError("trace too short")
            self.n = int(self.n * 1.5) + 16
        else:
            raise RuntimeError("trace does not drain")
        self.pins, self.st, self.frames, self.beats = pins, st, frames, beats
        return pins

    def trim(self, margin=2):
        last = max((c for c, d in enumerate(self.pins.cyc) if busy(d)), default=0)
        self.pins.n = min(self.pins.n, last + 1 + margin)
        self.pins.cyc = self.pins.cyc[:self.pins.n]

    def cfg_changes(self):
        """The Lean cfg list: (cycle, every port's fields) at each change, with
        pcs_map_member (inMap) from the calendar (spec <conv-port-map>)."""
        out = []
        for c0, m in self.ctl:
            if c0 < self.pins.n:
                mp = self.map_at(c0)
                out.append((c0, {q: dict({k: v for k, v in m.get(q, pcfg()).items() if k in PCFG_KEYS},
                                         inMap=q in mp) for q in range(MAX_PORTS)}))
        return out

    def ports_seen(self):
        """Every port of the map at some point: port -> a speed code."""
        out = {}
        for c0, m in self.ctl:
            for q, sp in self.map_at(c0).items():
                out[q] = sp
        return out


def busy(d):
    """A cycle with something other than idle on it (cards.busy)."""
    if any(d.get(f) for f in ("txcVld", "ramWe", "ramRe", "txwVld", "txrVld", "rxVld", "rxdVld",
                              "rxcSegVld", "errTxwVld", "errTxrVld", "errRxVld", "errCoreVld")):
        return True
    for D, C in ((d.get("ptxD"), d.get("ptxC")), (d.get("prxD"), d.get("prxC"))):
        if D and any(c != 0xFF or w != 0x0707070707070707 for w, c in zip(D, C)):
            return True
    return False


def beats_of(items, per_beat=2):
    """A1 beats of segment lists (mac.pack), as client items."""
    return mac.pack(items, per_beat)[0]


def frame_stream(frames, gaps=None):
    """RX columns of frames (rx_frame_lanes column lists), back to back (the
    shortest gap D12 accepts; run_rx adds the idle columns A5's rate rule needs,
    spec <a5>) with gaps[i] idle columns after frame i (none by default)."""
    cols = []
    for i, f in enumerate(frames):
        cols += f + [IDLE_COL] * (0 if gaps is None else gaps[i])
    return cols


__all__ = ["Scen", "pcfg", "busy", "beats_of", "frame_stream", "NUM_SEG"]
