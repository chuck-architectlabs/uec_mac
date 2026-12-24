import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.RxModel

/-! Generated correctness obligations for `Component.rxModel`. -/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.RxModel

open Generated.Impl.RxModel

variable {N : Nat} {p : Params}

def ClausesForCauseHold (cause : ErrorCause) (p : Params)
    (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p) : Prop :=
  match cause with
  | .prxGap =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.prxNoGapInFrame
            p signals wires events state))
        signals wires events state
  | .prxRate =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.prxFramesWithinRate
            p signals wires events state))
        signals wires events state
  | .rxEnableChange =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.rxEnableChangesWhenDrained
            p signals wires events state))
        signals wires events state
  | .rxcBeat =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.rxcBeatsWellFormed
            p signals wires events state))
        signals wires events state
  | .rxcPort =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.rxcPortFollowsPrx
            p signals wires events state))
        signals wires events state
  | .rxcCalendar =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.rxcBeatsFollowCalendar
            p signals wires events state))
        signals wires events state
  | .rxcLate =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.rxcSegmentsInTime
            p signals wires events state))
        signals wires events state
  | .rxPacket =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.rxPacketsMatchFrames
            p signals wires events state))
        signals wires events state
  | .rxIncomplete =>
      designSpec.HoldsInDomainEnding .operational
        (fun endsTrace signals wires events state =>
          endsTrace = true →
          ((designSpec.clauses .operational).predicate Operational.Clause.rxPacketsComplete
            p signals wires events state))
        signals wires events state
  | .statRxEvent =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.statRxEventsLegal
            p signals wires events state))
        signals wires events state
  | .statRxMismatch =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.statRxEventsMatch
            p signals wires events state))
        signals wires events state
  | .statRxIncomplete =>
      designSpec.HoldsInDomainEnding .operational
        (fun endsTrace signals wires events state =>
          endsTrace = true →
          ((designSpec.clauses .operational).predicate Operational.Clause.statRxEventsComplete
            p signals wires events state))
        signals wires events state
  | .errRxEvent =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.errRxEventsLegal
            p signals wires events state))
        signals wires events state
  | .errRxMismatch =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.errRxEventsMatch
            p signals wires events state))
        signals wires events state
  | .errRxIncomplete =>
      designSpec.HoldsInDomainEnding .operational
        (fun endsTrace signals wires events state =>
          endsTrace = true →
          ((designSpec.clauses .operational).predicate Operational.Clause.errRxEventsComplete
            p signals wires events state))
        signals wires events state
  | _ => True

def CorrectlyComputed (implementation : Implementation p) : Prop :=
  ∀ {N : Nat} (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p),
    let result := run implementation (N := N) (designSpec.activationTrace .operational wires)
      signals.prx_vld signals.prx_port signals.prx_d signals.prx_c signals.rxc_vld signals.rxc_port signals.rxc_seg_vld signals.rxc_sop signals.rxc_eop signals.rxc_eop_bytes signals.rxc_data signals.rxc_eop_err signals.rxc_err_cause signals.stat_rx_vld signals.stat_rx_port signals.stat_rx_drop signals.stat_rx_len signals.stat_rx_mc signals.stat_rx_bc signals.stat_rx_ctl signals.stat_rx_cause signals.stat_rx_oor signals.stat_rxd_vld signals.stat_rxd_port signals.stat_rxd_n_runt signals.stat_rxd_n_dis signals.stat_rxd_n_lost signals.err_rx_vld signals.err_rx_port signals.err_rx_code signals.err_core_vld signals.err_core_port signals.err_core_code wires.cfg wires.operationalActive
    let wires := withProducedWires wires result
    let events := withProducedEvents events result
    let state := withProducedState state result
    designSpec.WireHolds .rxIn signals wires events state ∧
      designSpec.WireHolds .rxStep signals wires events state ∧
      designSpec.EventHolds .rxcSlot signals wires events state ∧
      designSpec.EventHolds .rxEnd signals wires events state ∧
      designSpec.EventHolds .prxCycle signals wires events state ∧
      designSpec.EventHolds .rxcBeat signals wires events state ∧
      designSpec.EventHolds .rxcEop signals wires events state ∧
      designSpec.EventHolds .rxSopLatency signals wires events state ∧
      designSpec.StateHolds .rx signals wires events state

def Sound (implementation : Implementation p) : Prop :=
  ∀ {N : Nat} (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p) (cause : ErrorCause),
    let result := run implementation (N := N) (designSpec.activationTrace .operational wires)
      signals.prx_vld signals.prx_port signals.prx_d signals.prx_c signals.rxc_vld signals.rxc_port signals.rxc_seg_vld signals.rxc_sop signals.rxc_eop signals.rxc_eop_bytes signals.rxc_data signals.rxc_eop_err signals.rxc_err_cause signals.stat_rx_vld signals.stat_rx_port signals.stat_rx_drop signals.stat_rx_len signals.stat_rx_mc signals.stat_rx_bc signals.stat_rx_ctl signals.stat_rx_cause signals.stat_rx_oor signals.stat_rxd_vld signals.stat_rxd_port signals.stat_rxd_n_runt signals.stat_rxd_n_dis signals.stat_rxd_n_lost signals.err_rx_vld signals.err_rx_port signals.err_rx_code signals.err_core_vld signals.err_core_port signals.err_core_code wires.cfg wires.operationalActive
    cause ∉ result.errors →
      ClausesForCauseHold cause p signals
        (withProducedWires wires result) (withProducedEvents events result) (withProducedState state result)

def Complete (implementation : Implementation p) : Prop :=
  ∀ {N : Nat} (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p) (cause : ErrorCause),
    let result := run implementation (N := N) (designSpec.activationTrace .operational wires)
      signals.prx_vld signals.prx_port signals.prx_d signals.prx_c signals.rxc_vld signals.rxc_port signals.rxc_seg_vld signals.rxc_sop signals.rxc_eop signals.rxc_eop_bytes signals.rxc_data signals.rxc_eop_err signals.rxc_err_cause signals.stat_rx_vld signals.stat_rx_port signals.stat_rx_drop signals.stat_rx_len signals.stat_rx_mc signals.stat_rx_bc signals.stat_rx_ctl signals.stat_rx_cause signals.stat_rx_oor signals.stat_rxd_vld signals.stat_rxd_port signals.stat_rxd_n_runt signals.stat_rxd_n_dis signals.stat_rxd_n_lost signals.err_rx_vld signals.err_rx_port signals.err_rx_code signals.err_core_vld signals.err_core_port signals.err_core_code wires.cfg wires.operationalActive
    ClausesForCauseHold cause p signals
      (withProducedWires wires result) (withProducedEvents events result) (withProducedState state result) →
      cause ∉ result.errors

structure Correctness (implementation : Implementation p) : Prop where
  observe : CorrectlyComputed implementation
  sound : Sound implementation
  complete : Complete implementation

end mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.RxModel
