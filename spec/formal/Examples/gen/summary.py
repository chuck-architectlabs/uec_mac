"""Summarize what each evaluated example exercised (run/build/vera2/examples.json)."""
import json, sys
d = json.load(open(sys.argv[1] if len(sys.argv) > 1 else "run/build/vera2/examples.json"))
for e in d["examples"]:
    rows = {r["name"]: r for r in e["rows"]}
    bad = [(c["name"], c["actual"], c["expected"]) for c in e["clauses"] if c["mismatch"]]
    fails = [c["name"] for c in e["clauses"] if c["actual"] != "pass"]
    txf, rxp, starts, extra, delays = [], [], 0, 0, []
    for v in rows["txStep"]["values"]:
        if not isinstance(v, dict): continue
        ck = v["checks"]
        for f in ck["frames"]:
            txf.append((len(f["observed"]), "cut" if f["cut"] else "whole", f["expected"] == f["observed"]))
        starts += ck["starts"]; extra += ck["extraIdle"]
    for v in rows["rxStep"]["values"]:
        if not isinstance(v, dict): continue
        for k in v["checks"]["pkts"]:
            rxp.append((len(k["observed"]["bytes"]), k["observed"]["cause"], k["expected"] == k["observed"]))
        if v["checks"]["slotDelay"]: delays.append(v["checks"]["slotDelay"])
    tx = rows["tx"]["values"]; rx = rows["rx"]["values"]
    fin_tx = tx[-1]["ports"] if isinstance(tx[-1], dict) else []
    fin_rx = rx[-1]["ports"] if isinstance(rx[-1], dict) else []
    nz = lambda c: {k: v for k, v in c.items() if v}
    print(f"== {e['name']}  mismatches={bad}  failing={fails}")
    print(f"   TX frames {txf}  starts={starts} extraIdle={extra}")
    print(f"   RX pkts {rxp}  beats={len(delays)}")
    for q, pt in enumerate(fin_tx):
        if nz(pt["exp"]) or nz(pt["obs"]): print(f"   tx[{q}] exp={nz(pt['exp'])} obs={nz(pt['obs'])}")
    for q, pt in enumerate(fin_rx):
        if nz(pt["exp"]) or nz(pt["obs"]): print(f"   rx[{q}] exp={nz(pt['exp'])} obs={nz(pt['obs'])}")
