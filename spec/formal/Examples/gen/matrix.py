#!/usr/bin/env python3
"""Generate Examples/Matrix.lean: the port-map matrix of the Scenario cards
section, every row with every slot placement, traffic on all its ports at once
in both directions.

Each trace enables every port of its map in TX and RX, drives both calendars,
and sends each port three packets on IF-TXC and three frames on IF-PRX. Every
packet carries the self-checking header after its MAC header (test id, port,
sequence number, length), so a misrouted or reordered packet differs in its
bytes. The Lean model checks every output byte (ptxFramesMatchPackets,
rxPacketsMatchFrames) per port.

Each port gets a TX buffer region of 4 k rows (k x 200G; region sizes are cfg,
kept at rev 526's, impact_rev615.md Q1), legal for its speed on every build
(A2 with one segment of headroom: xoff as high as allowed, xon its least).
ptx_req_port names every calendar slot, an unused id on a free one; rxc_port
follows prx_port by the MAC's RX pipeline delay. PM-MIX drives a random
txc_port on cycles with txc_vld = 0 (don't-care, spec <sig-txc-port>).

Run from spec/formal:  python3 Examples/gen/matrix.py

With no MAC_BUILD in the environment it writes every build of the build
matrix: Examples/Matrix.lean for exParams and
BuildMatrix/Matrix_S<SEG_W>x<NUM_SEG>.lean for the others (evaluated
by Examples/gen/build_matrix.py), each trace name ending in that suffix
(_S8x4, _S4x6; none on 16x2).
"""

import os
import random
import sys

sys.path.insert(0, os.path.dirname(__file__))
import cards  # noqa: E402
from mac import *  # noqa: E402,F401,F403

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(out_dir(), f"Matrix{SUFFIX}.lean")

SPEED = {"200G": 0, "400G": 1, "800G": 2, "1.6T": 3}
PLACES = ["interleaved", "clustered", "random"]
# PM-MIX as the spec gives it: 800G at 0 in slots 0, 3, 5, 6; 400G at 4 in
# slots 1, 7; 200G at 6 in slot 2; 200G at 7 in slot 4.
PM_MIX = ({0: 2, 4: 1, 6: 0, 7: 0}, [0, 4, 6, 0, 7, 0, 0, 4])


def rows():
    """(name, description, ports {id: speed code}, calendar)."""
    out = []
    one = {"200G": 5, "400G": 6, "800G": 4, "1.6T": 0}
    for sp, q in one.items():
        ports = {q: SPEED[sp]}
        if sp == "200G":
            hows = list(range(MAX_PORTS))
        elif sp == "1.6T":
            hows = ["interleaved"]
        else:
            hows = PLACES
        for how in hows:
            tag = f"Slot{how}" if isinstance(how, int) else how.capitalize()
            out.append((f"mx1x{sp.replace('.', '')}{tag}", f"1 port: {sp} at id {q}", ports,
                        calendar(ports, how, seed=len(out))))
    same = {2: {"200G": [1, 6], "400G": [2, 4], "800G": [0, 4]},
            3: {"200G": [0, 3, 7], "400G": [0, 2, 6]},
            4: {"200G": [1, 2, 5, 6], "400G": [0, 2, 4, 6]}}
    for n, m in same.items():
        for sp, ids in m.items():
            ports = {q: SPEED[sp] for q in ids}
            for how in PLACES:
                out.append((f"mx{n}x{sp}{how.capitalize()}",
                            f"{n} ports, same speed: {sp} at ids {', '.join(map(str, ids))}",
                            ports, calendar(ports, how, seed=len(out))))
    out.append(("mxPmMix", "PM-MIX: 800G at 0, 400G at 4, 200G at 6 and 7", *PM_MIX))
    pm8 = {q: 0 for q in range(MAX_PORTS)}
    for how in ("interleaved", "random"):
        out.append((f"mxPm8{how.capitalize()}", "PM-8: eight 200G ports at ids 0 to 7", pm8,
                    calendar(pm8, how, seed=len(out))))
    for i in range(3):
        ports = random_mix(100 + i)
        out.append((f"mxRandomMix{i + 1}", "random legal mix: " + ", ".join(
            f"{SPEED_NAME[sp]} at {q}" for q, sp in sorted(ports.items())), ports,
                    calendar(ports, "random", seed=200 + i)))
    # Coverage (spec <scenario-cards-and-stimulus-i12>, 1 to MAX_PORTS ports): a mix of seven ports.
    ports = {0: 1, **{q: 0 for q in range(2, 8)}}
    out.append(("mxRandomMix4", "random legal mix of seven ports: 400G at 0, 200G at 2 to 7", ports,
                calendar(ports, "random", seed=203)))
    return out


def random_mix(seed):
    """A random legal port map with at least two speeds: ids multiples of k,
    id ranges disjoint, all slots used or not."""
    rnd = random.Random(seed)
    while True:
        ports, q = {}, 0
        while q < MAX_PORTS:
            sp = rnd.choice([0, 0, 1, 1, 2])
            k = 1 << sp
            if q % k or q + k > MAX_PORTS:
                sp, k = 0, 1
            if rnd.random() < 0.85:
                ports[q] = sp
            q += k
        if len(set(ports.values())) >= 2 and len(ports) >= 3:
            return ports


def tagged(L, test, q, seq, **kw):
    """A packet with the self-checking header after the MAC header: test id,
    port, sequence number and length (2 bytes), then the payload."""
    p = packet(L, seed=test * 16 + q * 4 + seq, **kw)
    body = p[:-4]
    body[14:19] = [test & 0xFF, q, seq, L >> 8, L & 0xFF]
    return body + le32(crc(body))


def build(test, name, desc, ports, cal):
    n = 200
    pins = Pins(n)
    order = sorted(ports)
    # REGION_ROWS k rows per k x 200G port.
    cfg, tx_cfg, base_row = {}, {}, 0
    for q in order:
        k = 1 << ports[q]
        size = REGION_ROWS * k
        cfg[q] = dict(enTx=True, enRx=True, speed=ports[q], base=base_row, thres=0, **a2_cfg(k, size))
        tx_cfg[q] = dict(base=base_row, size=size, thres=0)
        base_row += size
    assert base_row <= TX_DF_DEPTH

    # TX: three packets a port, beats dealt round robin over the ports.
    lens = [64, 129, 71, 100, 65, 200, 72, 66]
    das = [PEER, MC, BC]
    per = {}
    for i, q in enumerate(order):
        pk = []
        for s in range(3):
            L = lens[(i + s) % len(lens)]
            fcs = FcsCtrl.PASS if (i + s) % 5 == 4 else FcsCtrl.GENERATE
            pk.append(segments(tagged(L, test, q, s, da=das[(i + s) % 3]), fcs))
        per[q] = pack(pk)[0]                # A1 beats of the port's packets
    beats, cy = {}, 0
    while any(per.values()):
        for q in order:
            if per[q]:
                beats[cy] = (q, per[q].pop(0))
                cy += 1
    slots = slot_ports(ports, cal, n)
    reqs = {t: slots[t] for t in range(n - RTN) if cal[t % MAX_PORTS] is not None}
    run_tx(pins, tx_cfg, beats, reqs, slots=slots, idle_port=test if name.startswith("mxPmMix") else None)

    # RX: three frames a port on its own slots, one with /E/.
    streams = {}
    for i, q in enumerate(order):
        items = []
        for s in range(3):
            L = lens[(i + s + 3) % len(lens)]
            inject = {30: C_E} if (i + s) % 4 == 3 else None
            items += [rx_frame_lanes(tagged(L, test, q, 8 + s, da=das[(i + s + 1) % 3]),
                                     inject=inject), "idle"]
        streams[q] = cards.stream(items)[0]
    run_rx(pins, slots, set(order), streams, lambda q, c: True, speed=ports)
    cards.trim(pins, cards.Place(5, 0, 2))   # any placement but PM-1 is trimmed
    cal_txt = " ".join("-" if x is None else str(x) for x in cal)
    doc = (f"Port-map matrix (spec <port-map-matrix>), {desc}; slots {cal_txt} (- free). Every port is enabled in TX "
           "and RX with its own buffer region; each sends three packets on IF-TXC, dealt one "
           "beat per cycle round robin over the ports, and receives three frames on IF-PRX in "
           "its own slots, all at once. Every packet carries the self-checking header (test "
           f"{test}, port, sequence, length). Each port's region is {REGION_ROWS} k rows (k x 200G). "
           "ptx_req_port names every slot (an unused id, with no request, on a free one), rxc_port every "
           "cycle is prx_port of the MAC's RX pipeline delay before (spec <sig-rxc-port>)."
           + (" txc_port names a random id on every cycle with txc_vld = 0, where it has no effect "
              "(spec <sig-txc-port>)." if name.startswith("mxPmMix") else "")
           + cards.bus_doc())
    notes = [(0, "client beats of every port, round robin", ["txc_port"])]
    cards.emit(name + SUFFIX, doc, pins, [(0, cfg)], notes,
               cards.required(cards.TX_REQUIRED + cards.RX_REQUIRED, ports), map_ports=ports)


HEADER = '''import mac_top_pack_unpack_pilot.spec.formal.Examples.Support

/-!
# Pilot B port-map matrix examples (generated)

Generated by `gen/matrix.py` with the behavioral MAC of `gen/mac.py`. Every row of
the port-map matrix in the Scenario cards section, with each slot placement:
interleaved, clustered and random, and every position for a single 200G port.
Each trace has traffic on all its ports at once, in both directions; every
clause is expected to pass. Do not edit: rerun the generator. All use
`{PARAMS}`.{BUILD}
-/

namespace mac_top_pack_unpack_pilot.spec.formal.Examples.Matrix{SUFFIX}

'''


def main():
    if for_each_build(__file__):
        return
    cards.BUILT.clear()
    for test, (name, desc, ports, cal) in enumerate(rows()):
        build(test + 1, name, desc, ports, cal)
    cards.write_module("Matrix", HEADER, [(b["name"], cards.section(b)) for b in cards.BUILT.values()])


if __name__ == "__main__":
    main()
