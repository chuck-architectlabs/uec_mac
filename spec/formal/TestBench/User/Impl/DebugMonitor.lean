import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.DebugMonitor

/-!
# Debug monitor

Runs in the operational domain. Computes the waveform debug rows (display
only; no clause reads them): `ptxCols` and `prxCols` (the IF-PTX answer's and
the IF-PRX cycle's columns as tokens, spec <d5>, <d12>), `ptxFrames` and
`prxFrames` (frame starts and ends with the port and L, <conv-frame>),
`txcSegs` and `rxcSegs` (the client beats' segments, <d2>, <d16>), `rxcPair`
(the IF-PRX cycle the IF-RXC beat pairs with and the RX pipeline delays still
alive, <d16>, <sig-rxc-port>) and `prxBucket` (the A5 bucket levels, <a5>),
both from the RX model's `rxStep` wire, and the `dbg` state, the per-port frame
decoder the frame rows need. Every output is
the spec's decode function (`Spec/Bytes.lean`, "Waveform debug rows") applied
to the cycle's pins and the `dbg` state before the cycle, which is this
monitor's state. It judges no clause.
-/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.DebugMonitor

open Generated.Impl.DebugMonitor

variable {p : Params}

/-- The spec's `dbg` state before this cycle. -/
structure State (_p : Params) where
  dbg : DbgState

def idle (p : Params) : Produced p :=
  { ptxCols := default
    prxCols := default
    ptxFrames := default
    prxFrames := default
    txcSegs := default
    rxcSegs := default
    rxcPair := default
    prxBucket := default
    dbg := (designSpec.state .dbg).init p }

def init (p : Params) : State p :=
  { dbg := DbgState.init p }

/-- The cycle's IF-PTX answer, as the `dbg` state's input. -/
def ptxOf (p : Params) (x : CycleInput p) : Option (Nat × List Column) :=
  cycleCols p x.ptx_vld x.ptx_port x.ptx_d x.ptx_c

/-- The cycle's IF-PRX cycle, as the `dbg` state's input. -/
def prxOf (p : Params) (x : CycleInput p) : Option (Nat × List Column) :=
  cycleCols p x.prx_vld x.prx_port x.prx_d x.prx_c

/-- The rows of one cycle, from the `dbg` state before it (as
`Wires.Field.definition`). -/
def outputOf (p : Params) (st : DbgState) (x : CycleInput p) : Produced p :=
  { ptxCols := colsRow ((ptxOf p x).map (·.2))
    prxCols := colsRow ((prxOf p x).map (·.2))
    ptxFrames := (framesStep st.ptx (ptxOf p x)).2
    prxFrames := (framesStep st.prx (prxOf p x)).2
    txcSegs := segsRow p x.txc_vld x.txc_seg_vld x.txc_sop x.txc_eop x.txc_eop_bytes (some x.txc_fcs_ctrl)
    rxcSegs := segsRow p x.rxc_vld x.rxc_seg_vld x.rxc_sop x.rxc_eop x.rxc_eop_bytes none
    rxcPair := pairRow x.rxStep.checks
    prxBucket := bucketRow x.rxStep.checks
    dbg := st.step (ptxOf p x) (prxOf p x) }

def step (p : Params) (state : State p) (input : CycleInput p) :
    Vera.TestBench.StepResult (State p) (Produced p) ErrorCause :=
  { state := { dbg := state.dbg.step (ptxOf p input) (prxOf p input) }
    output := outputOf p state.dbg input
    errors := []
    messages := [] }

/-- No clause: nothing is judged at the end. -/
def finish (_p : Params) (_state : State _p) :
    Vera.TestBench.FinishResult ErrorCause :=
  { errors := []
    messages := [] }

def implementation (p : Params) : Implementation p where
  State := State p
  init := init p
  idle := idle p
  step := step p
  finish := finish p

end mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.DebugMonitor
