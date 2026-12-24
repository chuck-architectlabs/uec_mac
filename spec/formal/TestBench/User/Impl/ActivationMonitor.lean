import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.ActivationMonitor

/-!
# Activation monitor

Decodes the two global resets into the domain activations, judges the build
(`paramsWellFormed`, cause `parameters`) and A3's reset rule (`resetsTogether`,
cause `resetSplit`, spec <a3>, <sig-rst-txc-n-rst-core-n>).

The monitor runs on every cycle (the `.global` domain is always active) and
keeps no state. `paramsWellFormed` reads no signal, so its verdict is the same
on every cycle; it is reported once, by `finish`, which the runtime also calls
on an empty observation, where the clause is judged as well. `resetsTogether`
is judged on each cycle: the step reports `resetSplit` when rst_txc_n and
rst_core_n differ.
-/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.ActivationMonitor

open Generated.Impl.ActivationMonitor

variable {p : Params}

/-- No state: the activations are combinational and the build is fixed. -/
structure State (_p : Params) where

def idle (p : Params) : Produced p :=
  { operationalActive := default
    resetActive := default }

def init (p : Params) : State p :=
  {}

/-- `operationalActive`: both global resets deasserted (as the spec's wire). -/
def operationalActiveOf (x : CycleInput p) : Bool := x.rst_txc_n && x.rst_core_n

/-- `resetActive`: either global reset asserted (as the spec's wire). -/
def resetActiveOf (x : CycleInput p) : Bool := !(x.rst_txc_n && x.rst_core_n)

/-- A3 (spec <a3>): the two global resets are equal in the cycle. -/
def resetsOk (x : CycleInput p) : Bool := x.rst_txc_n == x.rst_core_n

/-- The causes a cycle reports: `resetSplit` when its resets differ. -/
def stepErrors (x : CycleInput p) : List ErrorCause :=
  if resetsOk x then [] else [.resetSplit]

def resetText (b : Bool) : String := if b then "deasserted (1)" else "asserted (0)"

def step (p : Params) (state : State p) (input : CycleInput p) :
    Vera.TestBench.StepResult (State p) (Produced p) ErrorCause :=
  { state := state
    output := { operationalActive := operationalActiveOf input
                resetActive := resetActiveOf input }
    errors := stepErrors input
    messages :=
      if resetsOk input then []
      else [s!"resetSplit (resetsTogether): rst_txc_n is {resetText input.rst_txc_n} but " ++
        s!"rst_core_n is {resetText input.rst_core_n}; A3: the global resets are asserted " ++
        "together, as one power-on reset, and deassert in the same cycle"] }

/-- `paramsWellFormed` as a Boolean. -/
def paramsOk (p : Params) : Bool := decide (ParamsWellFormed p)

/-- The parameters as the message shows them. -/
def paramsText (p : Params) : String :=
  s!"MAX_PORTS {p.MAX_PORTS}, OUT_N {p.OUT_N}, NUM_SEG {p.NUM_SEG}, SEG_W {p.SEG_W}, " ++
  s!"EOP_BYTES_W {p.EOP_BYTES_W}, FCS_PRESENT {p.FCS_PRESENT}, " ++
  s!"MAX_PKT_BYTES {p.MAX_PKT_BYTES}, TX_DF_DEPTH {p.TX_DF_DEPTH}, AW {p.AW}, " ++
  s!"BANK_W {p.BANK_W}, TX_DF_MEM_RD_LAT {p.TX_DF_MEM_RD_LAT}, " ++
  s!"RX_FIFO_DEPTH_MAX {p.RX_FIFO_DEPTH_MAX}, PCS_RTN_DLY {p.PCS_RTN_DLY}, MC_LIST_N {p.MC_LIST_N}"

/-- The rules of the build table the build breaks, for the message
(spec <build-parameters>, <conv-build>): a build is one choice of SEG_W, every
other parameter at its fixed Pilot B value. -/
def paramsBroken (p : Params) : List String :=
  let rules : List (String × Bool) := [
    ("MAX_PORTS = 8", p.MAX_PORTS == 8),
    ("MAX_PORTS <= 2^PW", decide (p.MAX_PORTS ≤ 2 ^ portW)),
    ("OUT_N = 16", p.OUT_N == 16),
    ("NUM_SEG by SEG_W: 6 at 4, 4 at 8, 2 at 16",
      (p.SEG_W == 4 && p.NUM_SEG == 6) || (p.SEG_W == 8 && p.NUM_SEG == 4) ||
        (p.SEG_W == 16 && p.NUM_SEG == 2)),
    ("EOP_BYTES_W = log2(8 x SEG_W)", 2 ^ p.EOP_BYTES_W == wordBytes * p.SEG_W),
    ("FCS_PRESENT = 1", p.FCS_PRESENT == 1),
    ("MAX_PKT_BYTES = 9216, MAX_PKT_BYTES + 8 x SEG_W fits lenW",
      decide (p.MAX_PKT_BYTES = 9216 ∧ p.MAX_PKT_BYTES + p.segBytes < 2 ^ lenW)),
    ("TX_DF_DEPTH = 256, AW = 8", decide (p.TX_DF_DEPTH = 256 ∧ p.AW = 8)),
    ("BANK_W = clog2(IN_W)", decide (p.IN_W ≤ 2 ^ p.BANK_W ∧ 2 ^ p.BANK_W < 2 * p.IN_W)),
    ("buffer word count fits a cfg word-count field", decide (p.bufWords < 2 ^ cfgWordsW)),
    ("TX_DF_MEM_RD_LAT = 1", p.TX_DF_MEM_RD_LAT == 1),
    ("RX_FIFO_DEPTH_MAX = 1 + min(MAX_PORTS - 1, 3)",
      decide (p.RX_FIFO_DEPTH_MAX = 1 + min (p.MAX_PORTS - 1) 3)),
    ("PCS_RTN_DLY = 7", p.PCS_RTN_DLY == 7),
    ("MC_LIST_N = 8", p.MC_LIST_N == 8)]
  rules.filterMap fun (name, ok) => if ok then none else some name

def finishErrors (p : Params) : List ErrorCause :=
  if paramsOk p then [] else [.parameters]

def finish (p : Params) (_state : State p) :
    Vera.TestBench.FinishResult ErrorCause :=
  { errors := finishErrors p
    messages :=
      if paramsOk p then []
      else [s!"parameters (paramsWellFormed): the build is not legal (section 2): " ++
        s!"{", ".intercalate (paramsBroken p)}; build: {paramsText p}"] }

def implementation (p : Params) : Implementation p where
  State := State p
  init := init p
  idle := idle p
  step := step p
  finish := finish p

end mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.ActivationMonitor
