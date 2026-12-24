#!/usr/bin/env python3
"""Print the testbench's messages on the mutation examples.

grass examples runs the testbench on every example but keeps only the error
causes (the runtime drops messages). This script builds a small Lean program,
under run/check_messages/ (ignored, like the rest of run/), that runs each
User/Impl component over each mutation of Examples/Mutations*.lean, as the
generated Environment does, and prints every message the components give, so
their wording can be read against the example's notes.

Run from spec/formal, with `module load lean; module load architect-formal;
module load lean` done:

    python3 TestBench/User/Check/check_messages.py [NAME ...]

NAME filters the mutations by substring (default: all of
Examples/gen/mutations_expected.json). The first run builds the mutation
modules (a few minutes).
"""

import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
FORMAL = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
WORK = os.path.join(FORMAL, "run", "check_messages")
NS = "mac_top_pack_unpack_pilot.spec.formal"
GEN = os.path.join(FORMAL, "TestBench", "Generated", "Impl")
SDK = "/mnt/hw/tools/customizable/payloads/grass/0.1.6/lib"


def signal_fields():
    """The Signals fields in declaration order, from Spec/Types.lean."""
    text = open(os.path.join(FORMAL, "Spec", "Types.lean")).read()
    body = text.split("structure Signals (N : Nat) (p : Params) where")[1].split("deriving")[0]
    return re.findall(r"^\s+(\w+)\s*:", body, re.M)


def input_builder(component, extra):
    """`fun n => { ... }` of the component's generated run, over a Signals
    value `s` and the extra traces (cfg, operationalActive)."""
    text = open(os.path.join(GEN, f"{component}.lean")).read()
    block = text.split("active fun n =>")[1].split("\n    }\n")[0]
    out = []
    for line in block.splitlines():
        m = re.match(r"\s+(\w+) := (.*)$", line)
        if not m:
            continue
        field, rhs = m.groups()
        if field in extra:
            out.append(f"{field} := {extra[field]} n")
        elif rhs.startswith("fun index0"):
            out.append(f"{field} := (fun index0 => s.{field} index0 n)")
        else:
            out.append(f"{field} := s.{field} n")
    return "{ " + ",\n        ".join(out) + " }"


def main_lean(names):
    fields = signal_fields()
    lets = "\n".join(f"  let some f_{f} := ex.signal .{f} | none" for f in fields)
    build = ", ".join(f"{f} := f_{f}" for f in fields)
    bmon = input_builder("BoundaryMonitor", {"operationalActive": "act"})
    tx = input_builder("TxModel", {"cfg": "cfg", "operationalActive": "act"})
    rx = input_builder("RxModel", {"cfg": "cfg", "operationalActive": "act"})
    calls = "\n".join(
        f'  report "{n}" {NS}.Examples.{mod}.{n}' for mod, n in names)
    return f'''import Vera2.Examples
import {NS}.Examples.Mutations
import {NS}.Examples.Mutations_S4x5F4
import {NS}.TestBench.Generated.Impl.Environment

open {NS}
open {NS}.TestBench

namespace CheckMessages

def toSignals (ex : Vera.Example designSpec) : Option (Signals ex.length ex.params) := do
{lets}
  pure {{ {build} }}

/-- `Vera.TestBench.run`, keeping the messages. -/
def runMsgs {{I O E : Type}} (impl : Vera.TestBench.Implementation I O E) (finishEmpty : Bool)
    {{N : Nat}} (active : Fin N → Bool) (input : Fin N → I) : List String :=
  let (state, wasActive, msgs) := (List.ofFn fun n : Fin N => n).foldl
    (fun (acc : impl.State × Bool × List String) n =>
      let (st, was, ms) := acc
      if active n then
        let r := impl.step st (input n)
        (r.state, true, ms ++ r.messages)
      else if was then
        let r := impl.cancel st
        (impl.init, false, ms ++ r.messages.map (s!"(stretch ended by reset at cycle {{n.val}}) " ++ ·))
      else (st, false, ms))
    (impl.init, false, [])
  if wasActive || (finishEmpty && N == 0) then msgs ++ (impl.finish state).messages else msgs

def report (name : String) (ex : Vera.Example designSpec) : IO Unit := do
  match toSignals ex with
  | none => IO.println s!"== {{name}}: a signal is missing"
  | some s =>
    let p := ex.params
    let act : Fin ex.length → Bool := fun n => s.rst_txc_n n && s.rst_core_n n
    let am := runMsgs (User.Impl.ActivationMonitor.implementation p) true (fun _ => true)
      fun n => {{ rst_txc_n := s.rst_txc_n n, rst_core_n := s.rst_core_n n }}
    let bIn : Fin ex.length → Generated.Impl.BoundaryMonitor.CycleInput p := fun n =>
      {bmon}
    let cfg : Fin ex.length → List PortCfg := fun n => User.Impl.BoundaryMonitor.cfgOf p (bIn n)
    let bm := runMsgs (User.Impl.BoundaryMonitor.implementation p) false act bIn
    let tIn : Fin ex.length → Generated.Impl.TxModel.CycleInput p := fun n =>
      {tx}
    let tm := runMsgs (User.Impl.TxModel.implementation p) false act tIn
    let rIn : Fin ex.length → Generated.Impl.RxModel.CycleInput p := fun n =>
      {rx}
    let rm := runMsgs (User.Impl.RxModel.implementation p) false act rIn
    IO.println s!"== {{name}}"
    for (who, ms) in [("activation", am), ("boundary", bm), ("tx", tm), ("rx", rm)] do
      for m in ms do IO.println s!"  [{{who}}] {{m}}"

end CheckMessages

open CheckMessages in
def main : IO Unit := do
{calls}
'''


def main(args):
    expected = json.load(open(os.path.join(FORMAL, "Examples", "gen", "mutations_expected.json")))
    names = []
    for n in expected:
        if args and not any(a in n for a in args):
            continue
        mod = "Mutations_S4x5F4" if n.endswith("_S4x5F4") else "Mutations"
        names.append((mod, n))
    os.makedirs(WORK, exist_ok=True)
    rel = os.path.relpath(FORMAL, WORK)
    src = os.path.relpath(os.path.dirname(os.path.dirname(os.path.dirname(FORMAL))), WORK)
    libs = ", ".join(f'"{SDK}/libformal_x2dlean_x2dsdk_{x}.a"'
                     for x in ("Slate", "Temporal", "Protocols", "Vera2", "HwProtocols"))
    with open(os.path.join(WORK, "lakefile.toml"), "w") as f:
        f.write(f'''name = "check-messages"
version = "0.1.0"

[[require]]
name = "mac-top-pack-unpack-pilot-formal"
path = "{rel}"

[[lean_lib]]
name = "CheckMutations"
srcDir = "{src}"
leanOptions = {{autoImplicit = false}}
roots = ["{NS}.Examples.Support", "{NS}.Examples.Mutations", "{NS}.Examples.Mutations_S4x5F4"]

[[lean_exe]]
name = "check-messages"
root = "Main"
moreLinkArgs = ["-Wl,--start-group", {libs}, "-Wl,--end-group", "-lleanshared"]
''')
    with open(os.path.join(WORK, "lean-toolchain"), "w") as f:
        f.write(open(os.path.join(FORMAL, "lean-toolchain")).read())
    with open(os.path.join(WORK, "Main.lean"), "w") as f:
        f.write(main_lean(names))
    r = subprocess.run(["lake", "build", "check-messages"], cwd=WORK, capture_output=True, text=True)
    if r.returncode:
        print(r.stdout[-6000:], r.stderr[-3000:])
        return 1
    # The program links libleanshared: run it in Lake's environment.
    return subprocess.run(["lake", "env", os.path.join(WORK, ".lake", "build", "bin", "check-messages")],
                          cwd=WORK).returncode


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
