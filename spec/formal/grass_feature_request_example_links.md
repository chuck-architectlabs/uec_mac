# Grass feature request: clickable links from examples to the English spec

Requested by Chuck (Pilot B review, message rev 641 item 3a). For the Architect product team
(Grass / architect-formal VS Code extension 0.0.6, grass payload 0.1.6).

## Problem

Grass links graph items to the English spec through `spec-links.json`: clauses, ports,
parameters, wires, events, state, coverage, waivers, performance. Examples are not graph items,
so an example in the Grass view has no link to the spec item it implements.

In Pilot B every example is a trace of a scenario card (spec labels `<card-N>` for the scenario
and `<card-N-expected>` for its Expected column, generated into `spec/english/spec.typ`). The
only connection a reviewer sees today is plain text at the start of the example's description,
for example "Card 15 (spec <card-15>) on PM-1: ...". To trace a waveform back to the spec, the
reviewer has to find that label in the spec by hand. The clause list under the waves is the same
for every example and does not say which clauses judge the card's expected items.

## Request

1. Let an example carry spec references, for example a field on `Vera.Example`
   (`specRefs : List String := []`, spec labels), or recognise the pattern `(spec <label>)` in an
   example's docstring and notes.
2. In the Grass view, render each reference as a link that opens the spec at that label, as the
   clause links do today (same label resolution as `grass links`).
3. Let a note reference spec labels too, so a note at cycle 0 that quotes a card's Expected item
   links to `<card-N-expected>`.
4. Optional: let an example name the clauses that judge each of its expected items, and show
   those clauses first (or highlighted) in the clause list under the waves, with the item's text.
5. Have `architect-formal grass links` check example references like the graph's: every label
   must resolve.

## Why

- Review traceability: card -> trace -> clause -> spec, all clickable, without leaving the view.
- Pilot B has about 960 traces over 30 cards and 3 builds; finding a card's text by hand for each
  is slow and error-prone.
- It makes visible which expected items have a check (the gap found on card 15: its expected
  item "Delivered packets identical to the run with no gaps" had no check on its trace).

## Acceptance

- Opening an example shows its card label(s) as links; clicking one opens `spec.typ` (or the
  rendered spec) at the label.
- `grass links` reports example references with the same resolution rules as graph links.
- No change for projects that do not use the field.

## Second request: the 300 s judging limit

Added at Chuck's request (Step 1 message, item 4c). `grass examples` judges each built example by
running the compiled `vera-examples` binary under a fixed 300 s timeout inside the grass payload
(`[vera2.__main__] Command '['lake', 'env', '.../vera-examples', '.../.report-*.json']' timed out
after 300 seconds`). No configuration raises it. In Pilot B it stopped card 22 at full size
(10 260 cycles, 13.7 MB of Lean) on every build although the example built (in about 1500 s in a
private job). Request: make the judging timeout configurable (config.py, environment variable or
command-line option), like the build limit, and report which example was being judged when it
expires. Workaround today: keep each trace short enough to judge within 300 s (card 22 runs at
about 3600 cycles with a faster example-MAC read rate).

## Workaround in Pilot B today

Each example's description and its first note quote the card's Expected text with its
`<card-N-expected>` label and list the checks that judge each item (plain text), and
`spec/formal/card_expectations.md` holds the expected-item table.
