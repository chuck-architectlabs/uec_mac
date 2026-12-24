#!/usr/bin/env python3
"""Check the testbench (TestBench/User/Impl) against the Step 0 examples.

`architect-formal grass examples config.py` evaluates every example twice:
the spec evaluator decides each clause on the example's pins (`clauses`:
expected and actual verdicts), and the generated stimulus adapter runs the
whole testbench (Generated/Impl/Environment.run over the User/Impl
components) on the same pins and records the ErrorCauses it reports
(`stimulus.reasons`). This script compares the two, per example:

  exact     the testbench's causes are exactly the causes of the clauses the
            evaluator finds failing (TestBenchSpec maps clauses to causes):
            no false error (sound on the example) and none missed (complete).
  positive  an example that expects no failing clause gets no error.
  target    a mutation gets at least its target clause's cause (the first
            clause of its `failing` list, as in gen/mutations_expected.json).

Run from spec/formal, after grass examples (before or after split.py):

    python3 TestBench/User/Check/check_examples.py [RESULT.json ...]

Per example verdicts go to run/build/vera2/check_examples.json (name ->
agree, positive, problems), which Examples/gen/card_coverage.py reads.

With no argument it reads Examples/'s result, run/build/vera2/examples.json
(examples.grass.json while view.py shows a selection), and the results that
`Examples/gen/build_matrix.py --keep` leaves under
run/build_matrix/<job>/.../run/build/vera2/examples.json (S16x2F4-full, the
other builds, the variants), if present.
Exit status 1 on any disagreement.
"""

import glob
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
FORMAL = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
VERA2 = os.path.join(FORMAL, "run", "build", "vera2")


def clause_causes():
    """Clause name -> ErrorCause name, parsed from Spec/TestBenchSpec.lean."""
    text = open(os.path.join(FORMAL, "Spec", "TestBenchSpec.lean")).read()
    body = text.split("def Clause.errorCause")[1].split("end Operational")[0]
    mapping = {}
    for line in body.splitlines():
        m = re.match(r"\s*\|\s*(.*?)=>\s*\.(\w+)", line)
        if m:
            for clause in re.findall(r"\.(\w+)", m.group(1)):
                mapping[clause] = m.group(2)
    glob_ = text.split("| .global =>")[1].split("| .operational")[0]
    for clause, cause in re.findall(r"\|\s*\.(\w+)\s*=>\s*\.(\w+)", glob_.split("errorCause")[1]):
        mapping[clause] = cause
    return mapping


def default_results():
    # Examples/'s result and each kept build_matrix.py job's (Examples/gen/results.py).
    sys.path.insert(0, os.path.join(FORMAL, "Examples", "gen"))
    import results
    return results.default_results()


def cause_of_reason(reason):
    return reason.rsplit(".", 1)[-1]


def check(path, causes, targets, report, verdicts):
    data = json.load(open(path))
    counts = dict(examples=0, positive=0, mutations=0, exact=0, ineligible=0, bad=0)
    for e in data["examples"]:
        name = e["declaration"].rsplit(".", 1)[-1]
        counts["examples"] += 1
        st = e.get("stimulus")
        if st is None or st["status"] == "ineligible":
            counts["ineligible"] += 1
            report.append(f"{name}: stimulus not run ({st and st.get('reasons')})")
            verdicts[name] = dict(agree=False, positive=None, problems=["stimulus not run"],
                                  asExpected=not e["issues"] and not any(c.get("mismatch") for c in e["clauses"]),
                                  expectedFail=[c["name"] for c in e["clauses"] if c["expected"] == "fail"])
            continue
        clauses = e["clauses"]
        expected_fail = [c["name"] for c in clauses if c["expected"] == "fail"]
        # The target is the first clause of the mutation's `failing` list
        # (gen/mutations_expected.json); the clause rows follow spec order.
        base = re.sub(r"_S\d+x\d+(F\d+)?(ADDR|DROP)?$", "", name)
        failing_decl = targets.get(name) or targets.get(base) or expected_fail
        actual_fail = [c["name"] for c in clauses if c["actual"] == "fail"]
        want = {causes[c] for c in actual_fail}
        got = {cause_of_reason(r) for r in st["reasons"] if "differs from the testbench" not in r}
        other = [r for r in st["reasons"] if "differs from the testbench" in r]
        problems = []
        if got != want:
            missing = sorted(want - got)
            extra = sorted(got - want)
            problems.append(f"testbench causes {sorted(got)} != evaluator's {sorted(want)}"
                            f" (missing {missing}, extra {extra}; failing clauses {actual_fail})")
        if other:
            problems.append("; ".join(other))
        if not expected_fail:
            counts["positive"] += 1
            if got:
                problems.append(f"positive example with testbench errors {sorted(got)}")
        else:
            counts["mutations"] += 1
            target = failing_decl[0]
            if causes[target] not in got:
                problems.append(f"target clause {target} ({causes[target]}) not reported")
        if any(c.get("mismatch") for c in clauses):
            problems.append("evaluator verdict differs from the example's expectation "
                            f"(expected failing {expected_fail}, actual {actual_fail})")
        if problems:
            counts["bad"] += 1
            report.append(f"{name}: " + " | ".join(problems))
        else:
            counts["exact"] += 1
        verdicts[name] = dict(agree=not problems, positive=not expected_fail, problems=problems,
                              asExpected=not e["issues"] and not any(c.get("mismatch") for c in clauses),
                              expectedFail=expected_fail)
    del data
    return counts


def main(args):
    files = args or default_results()
    if not files:
        print("no examples result found; run `architect-formal grass examples config.py` first")
        return 1
    causes = clause_causes()
    targets = json.load(open(os.path.join(FORMAL, "Examples", "gen", "mutations_expected.json")))
    total_bad = 0
    verdicts = {}
    for path in files:
        report = []
        counts = check(path, causes, targets, report, verdicts)
        total_bad += counts["bad"] + counts["ineligible"]
        rel = os.path.relpath(path, FORMAL)
        print(f"{rel}: {counts['examples']} examples ({counts['positive']} positive, "
              f"{counts['mutations']} with failing clauses): {counts['exact']} agree exactly, "
              f"{counts['bad']} disagree, {counts['ineligible']} not run")
        for line in report:
            print("  " + line)
    with open(os.path.join(VERA2, "check_examples.json"), "w") as f:
        json.dump(verdicts, f, indent=1)
    return 1 if total_bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
