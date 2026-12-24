# To do at the next regeneration (after Chuck's review)

Approved by Chuck:

1. Every example shows its card's Expected column: copy the spec's Expected text
   verbatim, cited by its `<card-N-expected>` label, into the example's description and
   a note at cycle 0, and under it list the clauses (and metamorphic or round-trip checks)
   that judge each expected item.
2. Card 15 gets its paired run: the same frames without the invalid cycles, compared
   by the metamorphic check, so "Delivered packets identical to the run with no gaps"
   is checked as written. Check every other card for an expected item phrased as a
   comparison with another run and add those pairs too.

Proposed, waiting for Chuck's OK:

3. Expected-column traceability check: a table (card_expectations.json) with one row
   per expected item of every card (verbatim text, spec label) and the checkers that
   judge it (clause, metamorphic pair, round trip, or Step 1 SVA), a script that fails
   when an item has no checker, and a negative test per item showing its checker fires.
   Report it in card_coverage.md.

Status: all three items done in the rev 641 Step 0 round (tag pilotB-step0-rev641): card_expectations.json/.md, check_expectations.py (134/134), paired runs incl. card 15 (metamorphic.py), expected text and checks in every card trace.
