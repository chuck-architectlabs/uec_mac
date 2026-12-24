import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.Environment
import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.ActivationMonitor
import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.BoundaryMonitor
import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.TxModel
import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.RxModel
import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.DebugMonitor

/-!
# Environment certificate

The assembled run computes every wire, event and state field (the components'
`observe`). It passes exactly when every clause holds on its traces (the
components' `sound` and `complete`, each clause through its owner and cause;
the debug monitor owns none and never reports). A denotation's traces agree
with the run's on every operational stretch (each field is computed from the
signals and the fields before it), so the clauses the denotation satisfies
hold on the run's traces too.
-/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.Environment

open Generated.Impl.Environment

variable {N : Nat} {p : Params}

/- The proofs never compute a step: keep the models' steps folded, so unifying
two of their applications compares their arguments only. -/
attribute [local irreducible] rxStep txStep

/-! ## Observe -/

private theorem correctlyComputed (p : Params) :
    Generated.Proof.Environment.CorrectlyComputed p := by
  intro N s
  obtain ⟨hoa, hra⟩ := (ActivationMonitor.correctness p).observe s (run p s).wires
    (run p s).events (run p s).state
  obtain ⟨hcfg, htxSop, hptxStart, hprxStart, hrxcSop, hcfgMap, hcalendar, hcfgChange,
    hbpChange, hstatTxw, hstatTxr, hstatRxd, herrTxw, herrTxr, herrRx, herrCore⟩ :=
    (BoundaryMonitor.correctness p).observe s (run p s).wires (run p s).events (run p s).state
  obtain ⟨htxIn, htxStep, hptxSlot, htxBeat, htxEop, htxFrame, htxStart, hptxSkip, hptxAnswer,
    htx⟩ := (TxModel.correctness p).observe s (run p s).wires (run p s).events (run p s).state
  obtain ⟨hrxIn, hrxStep, hrxcSlot, hrxEnd, hprxCycle, hrxcBeat, hrxcEop, hrxSopLatency, hrx⟩ :=
    (RxModel.correctness p).observe s (run p s).wires (run p s).events (run p s).state
  obtain ⟨hptxCols, hprxCols, hptxFrames, hprxFrames, htxcSegs, hrxcSegs, hrxcPair, hprxBucket, hdbg⟩ :=
    (DebugMonitor.correctness p).observe s (run p s).wires (run p s).events (run p s).state
  refine ⟨fun field => ?_, fun field => ?_, fun field => ?_⟩
  · cases field
    case operationalActive => exact hoa
    case resetActive => exact hra
    case cfg => exact hcfg
    case txIn => exact htxIn
    case txStep => exact htxStep
    case rxIn => exact hrxIn
    case rxStep => exact hrxStep
    case ptxCols => exact hptxCols
    case prxCols => exact hprxCols
    case ptxFrames => exact hptxFrames
    case prxFrames => exact hprxFrames
    case txcSegs => exact htxcSegs
    case rxcSegs => exact hrxcSegs
    case rxcPair => exact hrxcPair
    case prxBucket => exact hprxBucket
  · cases field
    case txSop => exact htxSop
    case ptxStart => exact hptxStart
    case prxStart => exact hprxStart
    case rxcSop => exact hrxcSop
    case ptxSlot => exact hptxSlot
    case rxcSlot => exact hrxcSlot
    case txBeat => exact htxBeat
    case txEop => exact htxEop
    case txFrame => exact htxFrame
    case txStart => exact htxStart
    case ptxSkip => exact hptxSkip
    case ptxAnswer => exact hptxAnswer
    case rxEnd => exact hrxEnd
    case prxCycle => exact hprxCycle
    case rxcBeat => exact hrxcBeat
    case rxcEop => exact hrxcEop
    case rxSopLatency => exact hrxSopLatency
    case cfgMap => exact hcfgMap
    case calendar => exact hcalendar
    case cfgChange => exact hcfgChange
    case bpChange => exact hbpChange
    case statTxw => exact hstatTxw
    case statTxr => exact hstatTxr
    case statRxd => exact hstatRxd
    case errTxw => exact herrTxw
    case errTxr => exact herrTxr
    case errRx => exact herrRx
    case errCore => exact herrCore
  · cases field
    case tx => exact htx
    case rx => exact hrx
    case dbg => exact hdbg


/-! ## Clauses of the run -/

/-- The run passes when no component reports: every clause holds on its
traces. -/
private theorem holds_of_passes (s : Signals N p) (hpasses : (run p s).Passes) :
    designSpec.Holds s (run p s).wires (run p s).events (run p s).state := by
  have hnil := List.eq_nil_iff_forall_not_mem.mp hpasses
  have hA : ∀ cause, cause ∉ (run p s).activationMonitor.errors := fun cause h =>
    hnil cause (List.mem_append_left _ (List.mem_append_left _ (List.mem_append_left _
      (List.mem_append_left _ h))))
  have hB0 : ∀ cause, cause ∉ (run p s).boundaryMonitor.errors := fun cause h =>
    hnil cause (List.mem_append_left _ (List.mem_append_left _ (List.mem_append_left _
      (List.mem_append_right _ h))))
  have hT0 : ∀ cause, cause ∉ (run p s).txModel.errors := fun cause h =>
    hnil cause (List.mem_append_left _ (List.mem_append_left _ (List.mem_append_right _ h)))
  have hR0 : ∀ cause, cause ∉ (run p s).rxModel.errors := fun cause h =>
    hnil cause (List.mem_append_left _ (List.mem_append_right _ h))
  have hB := fun cause => (BoundaryMonitor.correctness p).sound s (run p s).wires
    (run p s).events (run p s).state cause (hB0 cause)
  have hT := fun cause => (TxModel.correctness p).sound s (run p s).wires
    (run p s).events (run p s).state cause (hT0 cause)
  have hR := fun cause => (RxModel.correctness p).sound s (run p s).wires
    (run p s).events (run p s).state cause (hR0 cause)
  obtain ⟨hw, he, hst⟩ := correctlyComputed p s
  refine ⟨hw, he, hst, fun d => ?_⟩
  cases d
  case global =>
    intro c
    cases c
    · exact (ActivationMonitor.correctness p).sound s (run p s).wires (run p s).events
        (run p s).state .parameters (hA _)
    · exact (ActivationMonitor.correctness p).sound s (run p s).wires (run p s).events
        (run p s).state .resetSplit (hA _)
  case operational =>
    intro ep he c
    exact match c with
    | .ptxRequestsLegal => hB .ptxRequest ep he
    | .ptxReqPortLegal => hB .ptxReqPort ep he
    | .prxCyclesLegal => hB .prxCycle ep he
    | .prxSlotPortLegal => hB .prxSlot ep he
    | .configQuasiStatic => hB .configChange ep he
    | .portMapLegal => hB .portMap ep he
    | .ptxAnswersRequests => hB .ptxAnswer ep he
    | .rxNoIntDrop => hB .rxIntDrop ep he
    | .rxcVldOnlySegments => hB .rxcEmptyBeat ep he
    | .clientBeatsLegal => hT .clientBeat ep he
    | .clientBeatsFitRegion => hT .clientOverflow ep he
    | .txEnableChangesWhenDrained => hT .txEnableChange ep he
    | .ramReturnsWritten => hT .ramReturn ep he
    | .ramWritesMatchBeats => hT .ramWrite ep he
    | .txOverflowOnlyBeyondA2 => hT .txOverflow ep he
    | .ramReadsInOrder => hT .ramRead ep he
    | .ramReadsOnePort => hT .ramReadPort ep he
    | .ptxColumnsEncoded => hT .ptxEncoding ep he
    | .ptxGapsFollowDic => hT .ptxGap ep he
    | .ptxFramesStartSendable => hT .ptxStart ep he
    | .ptxFramesMatchPackets => hT .ptxFrame ep he
    | .ptxFrameLengthLegal => hT .ptxFrameLength ep he
    | .ptxUnderrunLegal => hT .ptxUnderrun ep he
    | .txFramesComplete => hT .txIncomplete ep he
    | .statTxEventsLegal => hT .statTxEvent ep he
    | .statTxEventsMatch => hT .statTxMismatch ep he
    | .statTxEventsComplete => hT .statTxIncomplete ep he
    | .errTxEventsLegal => hT .errTxEvent ep he
    | .errTxEventsMatch => hT .errTxMismatch ep he
    | .errTxEventsComplete => hT .errTxIncomplete ep he
    | .prxNoGapInFrame => hR .prxGap ep he
    | .prxFramesWithinRate => hR .prxRate ep he
    | .rxEnableChangesWhenDrained => hR .rxEnableChange ep he
    | .rxcBeatsWellFormed => hR .rxcBeat ep he
    | .rxcPortFollowsPrx => hR .rxcPort ep he
    | .rxcBeatsFollowCalendar => hR .rxcCalendar ep he
    | .rxcSegmentsInTime => hR .rxcLate ep he
    | .rxPacketsMatchFrames => hR .rxPacket ep he
    | .rxPacketsComplete => hR .rxIncomplete ep he
    | .statRxEventsLegal => hR .statRxEvent ep he
    | .statRxEventsMatch => hR .statRxMismatch ep he
    | .statRxEventsComplete => hR .statRxIncomplete ep he
    | .errRxEventsLegal => hR .errRxEvent ep he
    | .errRxEventsMatch => hR .errRxMismatch ep he
    | .errRxEventsComplete => hR .errRxIncomplete ep he
  case reset =>
    intro _ _ c
    exact c.elim


/-! ## A denotation's traces are the run's on each stretch -/

section Denotation

variable {s : Signals N p} {w : Wires N p} {e : Events N p} {st : State N p}

private theorem operationalActive_eq (hold : designSpec.Holds s w e st) :
    w.operationalActive = (run p s).wires.operationalActive := by
  have h1 : w.operationalActive = fun n => s.rst_txc_n n && s.rst_core_n n :=
    hold.wires .operationalActive
  have h2 : (run p s).wires.operationalActive = fun n => s.rst_txc_n n && s.rst_core_n n :=
    (correctlyComputed p s).1 .operationalActive
  rw [h1, h2]

private theorem resetActive_eq (hold : designSpec.Holds s w e st) :
    w.resetActive = (run p s).wires.resetActive := by
  have h1 : w.resetActive = fun n => !(s.rst_txc_n n && s.rst_core_n n) :=
    hold.wires .resetActive
  have h2 : (run p s).wires.resetActive = fun n => !(s.rst_txc_n n && s.rst_core_n n) :=
    (correctlyComputed p s).1 .resetActive
  rw [h1, h2]

set_option maxHeartbeats 1000000 in
/-- On an operational stretch, the wires and state of a denotation are the
run's: each is computed from the signals and the fields before it. -/
private theorem slices_eq (hold : designSpec.Holds s w e st) {ep : Temporal.Epoch N}
    (he : ep ∈ Temporal.Trace.epochs w.operationalActive) :
    Vera.Design.Sliceable.slice w ep = Vera.Design.Sliceable.slice (run p s).wires ep ∧
      Vera.Design.Sliceable.slice st ep = Vera.Design.Sliceable.slice (run p s).state ep := by
  have obs := correctlyComputed p s
  have he' : ep ∈ Temporal.Trace.epochs (run p s).wires.operationalActive :=
    operationalActive_eq hold ▸ he
  have hcfg : w.cfg.slice ep = (run p s).wires.cfg.slice ep :=
    (hold.wires .cfg ep he).trans (obs.1 .cfg ep he').symm
  have htxIn : w.txIn.slice ep = (run p s).wires.txIn.slice ep :=
    (hold.wires .txIn ep he).trans (obs.1 .txIn ep he').symm
  have hrxIn : w.rxIn.slice ep = (run p s).wires.rxIn.slice ep :=
    (hold.wires .rxIn ep he).trans (obs.1 .rxIn ep he').symm
  have hptxCols : w.ptxCols.slice ep = (run p s).wires.ptxCols.slice ep :=
    (hold.wires .ptxCols ep he).trans (obs.1 .ptxCols ep he').symm
  have hprxCols : w.prxCols.slice ep = (run p s).wires.prxCols.slice ep :=
    (hold.wires .prxCols ep he).trans (obs.1 .prxCols ep he').symm
  have htxcSegs : w.txcSegs.slice ep = (run p s).wires.txcSegs.slice ep :=
    (hold.wires .txcSegs ep he).trans (obs.1 .txcSegs ep he').symm
  have hrxcSegs : w.rxcSegs.slice ep = (run p s).wires.rxcSegs.slice ep :=
    (hold.wires .rxcSegs ep he).trans (obs.1 .rxcSegs ep he').symm
  have hdbg : st.dbg.slice ep = (run p s).state.dbg.slice ep :=
    (hold.state .dbg ep he).trans (obs.2.2 .dbg ep he').symm
  have hptxFrames : w.ptxFrames.slice ep = (run p s).wires.ptxFrames.slice ep := by
    have h1 := hold.wires .ptxFrames ep he
    have h2 := obs.1 .ptxFrames ep he'
    refine h1.trans (Eq.trans ?_ h2.symm)
    show (fun n => (framesStep ((st.dbg.slice ep).before n).ptx _).2) =
      (fun n => (framesStep (((run p s).state.dbg.slice ep).before n).ptx _).2)
    rw [hdbg]
    rfl
  have hprxFrames : w.prxFrames.slice ep = (run p s).wires.prxFrames.slice ep := by
    have h1 := hold.wires .prxFrames ep he
    have h2 := obs.1 .prxFrames ep he'
    refine h1.trans (Eq.trans ?_ h2.symm)
    show (fun n => (framesStep ((st.dbg.slice ep).before n).prx _).2) =
      (fun n => (framesStep (((run p s).state.dbg.slice ep).before n).prx _).2)
    rw [hdbg]
    rfl
  have htx : st.tx.slice ep = (run p s).state.tx.slice ep := by
    have h1 : st.tx.slice ep = Temporal.StateTrace.scan (TxState.init p)
        (fun st i => (txStep p i.1 st i.2).next)
        (fun n => (w.cfg.slice ep n, w.txIn.slice ep n)) := hold.state .tx ep he
    have h2 : (run p s).state.tx.slice ep = Temporal.StateTrace.scan (TxState.init p)
        (fun st i => (txStep p i.1 st i.2).next)
        (fun n => ((run p s).wires.cfg.slice ep n, (run p s).wires.txIn.slice ep n)) :=
      obs.2.2 .tx ep he'
    rw [h1, h2, hcfg, htxIn]
  have hrx : st.rx.slice ep = (run p s).state.rx.slice ep := by
    have h1 : st.rx.slice ep = Temporal.StateTrace.scan (RxState.init p)
        (fun st i => (rxStep p i.1 st i.2).next)
        (fun n => (w.cfg.slice ep n, w.rxIn.slice ep n)) := hold.state .rx ep he
    have h2 : (run p s).state.rx.slice ep = Temporal.StateTrace.scan (RxState.init p)
        (fun st i => (rxStep p i.1 st i.2).next)
        (fun n => ((run p s).wires.cfg.slice ep n, (run p s).wires.rxIn.slice ep n)) :=
      obs.2.2 .rx ep he'
    rw [h1, h2, hcfg, hrxIn]
  have htxStep : w.txStep.slice ep = (run p s).wires.txStep.slice ep := by
    have h1 : w.txStep.slice ep = fun n =>
        txStep p (w.cfg.slice ep n) ((st.tx.slice ep).before n) (w.txIn.slice ep n) :=
      hold.wires .txStep ep he
    have h2 : (run p s).wires.txStep.slice ep = fun n =>
        txStep p ((run p s).wires.cfg.slice ep n) (((run p s).state.tx.slice ep).before n)
          ((run p s).wires.txIn.slice ep n) :=
      obs.1 .txStep ep he'
    rw [h1, h2, hcfg, htxIn, htx]
  have hrxStep : w.rxStep.slice ep = (run p s).wires.rxStep.slice ep := by
    have h1 : w.rxStep.slice ep = fun n =>
        rxStep p (w.cfg.slice ep n) ((st.rx.slice ep).before n) (w.rxIn.slice ep n) :=
      hold.wires .rxStep ep he
    have h2 : (run p s).wires.rxStep.slice ep = fun n =>
        rxStep p ((run p s).wires.cfg.slice ep n) (((run p s).state.rx.slice ep).before n)
          ((run p s).wires.rxIn.slice ep n) :=
      obs.1 .rxStep ep he'
    rw [h1, h2, hcfg, hrxIn, hrx]
  have hrxcPair : w.rxcPair.slice ep = (run p s).wires.rxcPair.slice ep := by
    have h1 := hold.wires .rxcPair ep he
    have h2 := obs.1 .rxcPair ep he'
    refine h1.trans (Eq.trans ?_ h2.symm)
    show (fun n => pairRow ((w.rxStep.slice ep) n).checks) =
      (fun n => pairRow (((run p s).wires.rxStep.slice ep) n).checks)
    rw [hrxStep]
  have hprxBucket : w.prxBucket.slice ep = (run p s).wires.prxBucket.slice ep := by
    have h1 := hold.wires .prxBucket ep he
    have h2 := obs.1 .prxBucket ep he'
    refine h1.trans (Eq.trans ?_ h2.symm)
    show (fun n => bucketRow ((w.rxStep.slice ep) n).checks) =
      (fun n => bucketRow (((run p s).wires.rxStep.slice ep) n).checks)
    rw [hrxStep]
  refine ⟨?_, ?_⟩
  · show Wires.mk _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ = Wires.mk _ _ _ _ _ _ _ _ _ _ _ _ _ _ _
    rw [operationalActive_eq hold, resetActive_eq hold, hcfg, htxIn, htxStep, hrxIn, hrxStep,
      hptxCols, hprxCols, hptxFrames, hprxFrames, htxcSegs, hrxcSegs, hrxcPair, hprxBucket]
  · show State.mk _ _ _ = State.mk _ _ _
    rw [htx, hrx, hdbg]

/-- The clauses a denotation satisfies hold on the run's traces. -/
private theorem clauses_run (hold : designSpec.Holds s w e st) (d : Domain) :
    designSpec.ClausesHold (designSpec.clauses d) d s (run p s).wires (run p s).events
      (run p s).state := by
  cases d
  case global =>
    intro c
    cases c
    · exact hold.clauses .global .paramsWellFormed
    · exact hold.clauses .global .resetsTogether
  case operational =>
    intro ep he c
    have he0 : ep ∈ Temporal.Trace.epochs w.operationalActive :=
      (operationalActive_eq hold).symm ▸ he
    have h := hold.clauses .operational ep he0 c
    obtain ⟨hw, hs⟩ := slices_eq hold he0
    rw [hw, hs] at h
    cases c <;> exact h
  case reset =>
    intro _ _ c
    exact c.elim

end Denotation


/-- When every clause holds on the run's traces, no component reports. -/
private theorem passes_of_clauses (s : Signals N p)
    (hcl0 : ∀ d, designSpec.ClausesHold (designSpec.clauses d) d s (run p s).wires
      (run p s).events (run p s).state) :
    (run p s).Passes := by
  have hcl := hcl0 .operational
  have hA : ∀ cause, cause ∉ (run p s).activationMonitor.errors := fun cause =>
    (ActivationMonitor.correctness p).complete s (run p s).wires (run p s).events
      (run p s).state cause (match cause with
        | .parameters => hcl0 .global .paramsWellFormed
        | .resetSplit => hcl0 .global .resetsTogether
        | .clientBeat | .clientOverflow | .ptxRequest | .ptxReqPort | .prxCycle | .prxSlot | .prxGap
        | .prxRate | .ramReturn | .configChange | .portMap | .txEnableChange | .rxEnableChange
        | .ptxAnswer | .ramWrite | .txOverflow | .ramRead | .ramReadPort | .ptxEncoding
        | .ptxGap | .ptxStart | .ptxFrame | .ptxFrameLength | .ptxUnderrun | .txIncomplete
        | .statTxEvent | .statTxMismatch | .statTxIncomplete | .errTxEvent | .errTxMismatch
        | .errTxIncomplete | .rxcBeat | .rxcEmptyBeat | .rxcPort | .rxcCalendar | .rxcLate | .rxPacket
        | .rxIncomplete | .rxIntDrop | .statRxEvent | .statRxMismatch | .statRxIncomplete
        | .errRxEvent | .errRxMismatch | .errRxIncomplete => trivial)
  have hB : ∀ cause, cause ∉ (run p s).boundaryMonitor.errors := fun cause =>
    (BoundaryMonitor.correctness p).complete s (run p s).wires (run p s).events
      (run p s).state cause (match cause with
        | .ptxRequest => fun ep he => hcl ep he .ptxRequestsLegal
        | .ptxReqPort => fun ep he => hcl ep he .ptxReqPortLegal
        | .prxCycle => fun ep he => hcl ep he .prxCyclesLegal
        | .prxSlot => fun ep he => hcl ep he .prxSlotPortLegal
        | .configChange => fun ep he => hcl ep he .configQuasiStatic
        | .portMap => fun ep he => hcl ep he .portMapLegal
        | .ptxAnswer => fun ep he => hcl ep he .ptxAnswersRequests
        | .rxIntDrop => fun ep he => hcl ep he .rxNoIntDrop
        | .rxcEmptyBeat => fun ep he => hcl ep he .rxcVldOnlySegments
        | .parameters | .resetSplit | .clientBeat | .clientOverflow | .prxGap | .prxRate | .ramReturn
        | .txEnableChange | .rxEnableChange | .ramWrite | .txOverflow | .ramRead | .ramReadPort | .ptxEncoding
        | .ptxGap | .ptxStart | .ptxFrame | .ptxFrameLength | .ptxUnderrun | .txIncomplete
        | .statTxEvent | .statTxMismatch | .statTxIncomplete | .errTxEvent | .errTxMismatch
        | .errTxIncomplete | .rxcBeat | .rxcPort | .rxcCalendar | .rxcLate | .rxPacket | .rxIncomplete
        | .statRxEvent | .statRxMismatch | .statRxIncomplete | .errRxEvent | .errRxMismatch
        | .errRxIncomplete => trivial)
  have hT : ∀ cause, cause ∉ (run p s).txModel.errors := fun cause =>
    (TxModel.correctness p).complete s (run p s).wires (run p s).events
      (run p s).state cause (match cause with
        | .clientBeat => fun ep he => hcl ep he .clientBeatsLegal
        | .clientOverflow => fun ep he => hcl ep he .clientBeatsFitRegion
        | .txEnableChange => fun ep he => hcl ep he .txEnableChangesWhenDrained
        | .ramReturn => fun ep he => hcl ep he .ramReturnsWritten
        | .ramWrite => fun ep he => hcl ep he .ramWritesMatchBeats
        | .txOverflow => fun ep he => hcl ep he .txOverflowOnlyBeyondA2
        | .ramRead => fun ep he => hcl ep he .ramReadsInOrder
        | .ramReadPort => fun ep he => hcl ep he .ramReadsOnePort
        | .ptxEncoding => fun ep he => hcl ep he .ptxColumnsEncoded
        | .ptxGap => fun ep he => hcl ep he .ptxGapsFollowDic
        | .ptxStart => fun ep he => hcl ep he .ptxFramesStartSendable
        | .ptxFrame => fun ep he => hcl ep he .ptxFramesMatchPackets
        | .ptxFrameLength => fun ep he => hcl ep he .ptxFrameLengthLegal
        | .ptxUnderrun => fun ep he => hcl ep he .ptxUnderrunLegal
        | .txIncomplete => fun ep he => hcl ep he .txFramesComplete
        | .statTxEvent => fun ep he => hcl ep he .statTxEventsLegal
        | .statTxMismatch => fun ep he => hcl ep he .statTxEventsMatch
        | .statTxIncomplete => fun ep he => hcl ep he .statTxEventsComplete
        | .errTxEvent => fun ep he => hcl ep he .errTxEventsLegal
        | .errTxMismatch => fun ep he => hcl ep he .errTxEventsMatch
        | .errTxIncomplete => fun ep he => hcl ep he .errTxEventsComplete
        | .parameters | .resetSplit | .ptxRequest | .ptxReqPort | .prxCycle | .prxSlot | .prxGap | .prxRate
        | .configChange | .portMap | .rxEnableChange | .ptxAnswer | .rxcBeat | .rxcEmptyBeat
        | .rxcPort | .rxcCalendar | .rxcLate | .rxPacket | .rxIncomplete | .rxIntDrop | .statRxEvent
        | .statRxMismatch | .statRxIncomplete | .errRxEvent | .errRxMismatch | .errRxIncomplete => trivial)
  have hR : ∀ cause, cause ∉ (run p s).rxModel.errors := fun cause =>
    (RxModel.correctness p).complete s (run p s).wires (run p s).events
      (run p s).state cause (match cause with
        | .prxGap => fun ep he => hcl ep he .prxNoGapInFrame
        | .prxRate => fun ep he => hcl ep he .prxFramesWithinRate
        | .rxEnableChange => fun ep he => hcl ep he .rxEnableChangesWhenDrained
        | .rxcBeat => fun ep he => hcl ep he .rxcBeatsWellFormed
        | .rxcPort => fun ep he => hcl ep he .rxcPortFollowsPrx
        | .rxcCalendar => fun ep he => hcl ep he .rxcBeatsFollowCalendar
        | .rxcLate => fun ep he => hcl ep he .rxcSegmentsInTime
        | .rxPacket => fun ep he => hcl ep he .rxPacketsMatchFrames
        | .rxIncomplete => fun ep he => hcl ep he .rxPacketsComplete
        | .statRxEvent => fun ep he => hcl ep he .statRxEventsLegal
        | .statRxMismatch => fun ep he => hcl ep he .statRxEventsMatch
        | .statRxIncomplete => fun ep he => hcl ep he .statRxEventsComplete
        | .errRxEvent => fun ep he => hcl ep he .errRxEventsLegal
        | .errRxMismatch => fun ep he => hcl ep he .errRxEventsMatch
        | .errRxIncomplete => fun ep he => hcl ep he .errRxEventsComplete
        | .parameters | .resetSplit | .clientBeat | .clientOverflow | .ptxRequest | .ptxReqPort | .prxCycle
        | .prxSlot | .ramReturn | .configChange | .portMap | .txEnableChange | .ptxAnswer
        | .ramWrite | .txOverflow | .ramRead | .ramReadPort | .ptxEncoding | .ptxGap | .ptxStart | .ptxFrame
        | .ptxFrameLength | .ptxUnderrun | .txIncomplete | .statTxEvent | .statTxMismatch
        | .statTxIncomplete | .errTxEvent | .errTxMismatch | .errTxIncomplete | .rxcEmptyBeat
        | .rxIntDrop => trivial)
  have hD : ∀ cause, cause ∉ (run p s).debugMonitor.errors := fun cause =>
    (DebugMonitor.correctness p).complete s (run p s).wires (run p s).events
      (run p s).state cause trivial
  refine List.eq_nil_iff_forall_not_mem.mpr fun cause hmem => ?_
  simp only [Result.errors, List.mem_append] at hmem
  rcases hmem with (((h | h) | h) | h) | h
  · exact hA cause h
  · exact hB cause h
  · exact hT cause h
  · exact hR cause h
  · exact hD cause h

theorem correctness (p : Params) :
    Generated.Proof.Environment.Correctness p where
  observe := correctlyComputed p
  sound signals hpasses :=
    ⟨(run p signals).wires, (run p signals).events, (run p signals).state,
      holds_of_passes signals hpasses⟩
  complete signals := fun ⟨_, _, _, hold⟩ => passes_of_clauses signals (clauses_run hold)

end mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.Environment
