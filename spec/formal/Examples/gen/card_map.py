"""Which scenario card each Step 0 trace belongs to (spec <scenario-cards-and-stimulus>,
rev 641: cards 1 to 34 less 16, 21, 24 and 25, which are not in Pilot B, so 30
cards), for Examples/gen/card_coverage.py, coverage_report.py, the expected-item
display of cards.py (expected_items.py) and card_checks.py.

A trace name is a base name, then optionally a placement (200G, 400G, 800G: a
single port at a non-zero id), and a build suffix (_S<SEG_W>x<NUM_SEG> on 8x4
and 4x6, none on 16x2, exParams). `card_of` gives (cards, category, build);
the category is "card" for a card's traces, "cover" for the coverage-closure
traces (cards.CARDS_COVER), "matrix" for the port-map matrix, "other" for
traces that test one rule rather than a card, and "mutation".
"""

import re

BUILD = re.compile(r"_S(\d+)x(\d+)$")
PLACEMENT = re.compile(r"(200G|400G|800G)$")
DEFAULT = "S16x2"

# Base name -> cards (spec card numbers).
CARD = {
    "txCard1": [1], "txCard2Pass": [2], "txCard3Corrupt": [3], "txBackToBack": [4, 7],
    "txCard5_129B": [5], "txCard5Sizes": [5], "txCard6TwoEnds": [6], "txAmGaps": [8],
    "card8AmGapsPm4": [8], "card8AmGapsPm4Ref": [8],
    "txUnderrun": [9], "txUnderrunThres4": [9], "txUerr": [10], "txCard11Errors": [11],
    "card12Overflow": [12], "card12Reference": [12], "rxCauses": [13, 23], "rxCard14MinIpg": [14], "rxInvalidCycles": [15],
    "card17Reconfig": [17], "card17Reference": [17], "card18SlotsInterleaved": [18],
    "card18SlotsClustered": [18], "txCard19BeatRule": [19], "card19BeatRulePm4": [19],
    "card19BeatRulePm4Ref": [19],
    "card22TxStats": [22], "card22TxStatsView": [22], "rxCard23Stats": [23], "rxCard23StatsPm4": [23],
    "rxCheckOrder": [26], "card27Addr": [27], "rxCard28Runts": [28], "card28DropCauses": [28, 13],
    "card28DropStatsPm4": [28, 23], "card34SeqErr": [34], "card34SeqErrRef": [34],
    # rev 641 (message 3a): card 4's and card 7's own traces, and the paired runs
    # of cards 8 (single port) and 15.
    "txCard4": [4], "txCard7": [7], "txAmGapsRef": [8], "rxInvalidCyclesRef": [15],
}
# Cards whose port-map version waits on the user's answer: none in rev 615
# (cards 8, 19 and 23 on PM-4 were approved).
WAITING = {}
# Cards not in Pilot B (spec rev 615, change 2t), and card 26's overflow pair (2q).
NOT_USED = {16: "not in Pilot B (CLIENT_ORDER is MSB_FIRST only, rev 615)",
            21: "not in Pilot B (RX overflow is not tested, rev 615)",
            24: "not in Pilot B (mib_model counter reads)", 25: "not in Pilot B (csr_model sticky bits, irq)"}
PREFIX = [("card29Bp_", [29]), ("card30Rx_", [30]), ("card31Txdesc_", [31]),
          ("card32Rx_", [32]), ("card33Wrap_", [33])]
COVER = {"txEopSweep1", "txEopSweep2", "txEopSweep2a", "txEopSweep2b", "rxEopSweep1", "rxEopSweep2",
         "rxEopSweep2a", "rxEopSweep2b", "txJumbo", "rxJumbo", "txUnderrunN8", "txUnderrunN16",
         "txUnderrunN40", "txUnderrunN64", "txSopLastSegment", "txUnderrunUerr", "txAmPositions",
         "rxIpgPositions", "rxRuntBurst", "rxDisabledBurst", "txReactionR2", "txPcsCross",
         "rxPcsCross", "rxSopEopCross", "txSopEopCross", "seqShort", "rxCheckOrderDrop",
         "rxHandoutCluster400", "rxHandoutCluster800"}
OTHER = {"txRegionFull": "A2 at its limit (smallest region, its headroom free, txc_bp)",
         "txCutThrough": "D7 cut-through start"}
# Traces that break an assumption on purpose and are judged with it waived
# (plan section 7, per-test waivers): base name -> the assumptions.
# Card 22's overflow item runs per port in card22OvfP<q> (card 12's stimulus on
# that port; rev 641, Chuck's decision); card22TxStats keeps A2.
WAIVED = {"card12Overflow": ["clientBeatsFitRegion"]}
for _q in (0, 2, 4, 6):
    WAIVED[f"card22OvfP{_q}"] = ["clientBeatsFitRegion"]
    CARD[f"card22OvfP{_q}"] = [22]


# Examples/ (what `grass examples`, and the Grass view's "Build examples", evaluate):
# on S16x2 (exParams), one positive trace per scenario card (PM-1 or the first
# placement; card 12's overflow trace; the shortest boundary version of each of
# cards 29-33), the port-map matrix rows PM-MIX and PM-8, and every 16x2
# mutation (the negative tests). Every other S16x2 trace goes to BuildMatrix/
# (job S16x2-full of build_matrix.py); the 8x4 and 4x6 mutations run in their
# bus's job.
EXAMPLES = {
    # Cards.lean
    "txCard1", "txCard2Pass", "txCard3Corrupt", "txBackToBack", "txCard4", "txCard5Sizes", "txCard6TwoEnds",
    "txCard7",
    "txUnderrun", "txUerr", "txCard11Errors", "rxCauses", "rxCard14MinIpg",
    "rxInvalidCycles", "rxCheckOrder",
    # CardsMp.lean, CardsMp22.lean
    "card8AmGapsPm4", "card12Overflow", "card17Reconfig", "card18SlotsInterleaved", "card19BeatRulePm4",
    "card22TxStatsView", "rxCard23StatsPm4", "card27Addr", "rxCard28Runts", "card28DropCauses",
    "card34SeqErr",
    # CardsB29, CardsB3032, CardsB3133 (the shortest boundary version of each)
    "card29Bp_thres0_R0", "card30Rx_PM1ViewOwn", "card32Rx_PM1View", "card31Txdesc_PMMIX",
    "card33Wrap_PMMIX",
    # Matrix.lean
    "mxPmMix", "mxPm8Interleaved", "mxPm8Random",
}


def in_examples(name):
    """The trace goes to Examples/ (else to BuildMatrix/)."""
    if build_of(name) != DEFAULT:
        return False
    return name in EXAMPLES or card_of(name)[1] == "mutation"


def build_of(name):
    m = BUILD.search(name)
    if not m:
        return DEFAULT
    return f"S{m.group(1)}x{m.group(2)}"


def base_of(name):
    """(base name, False) without the build suffix and placement (the second
    field was LSB_FIRST, gone in rev 615)."""
    n = BUILD.sub("", name)
    n = PLACEMENT.sub("", n)
    return n, False


def card_of(name):
    """(cards, category, build) of a trace."""
    build = build_of(name)
    base, _ = base_of(name)
    if base.startswith("mut") or base == "txUnderrunAfterBackpressure":
        return ([12] if base in ("mutRegionOverfill", "mutOvfDropFits") else []), "mutation", build
    if base.startswith("rt"):
        return [], "roundtrip", build
    if base.startswith("mx") or base == "twoPorts":
        return [], "matrix", build
    if base in COVER:
        return [], "cover", build
    if base in OTHER:
        return [], "other", build
    cs = None
    if base in CARD:
        cs = list(CARD[base])
    else:
        for p, c in PREFIX:
            if base.startswith(p):
                cs = list(c)
    if cs is None:
        return [], "unknown", build
    return cs, "card", build


def waived(name):
    return WAIVED.get(base_of(name)[0], [])
