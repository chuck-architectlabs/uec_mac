import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.DebugMonitor

/-! Generated correctness obligations for `Component.debugMonitor`. -/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.DebugMonitor

open Generated.Impl.DebugMonitor

variable {N : Nat} {p : Params}

def ClausesForCauseHold (_cause : ErrorCause) (p : Params)
    (_signals : Signals N p) (_wires : Wires N p)
    (_events : Events N p) (_state : State N p) : Prop :=
  True

def CorrectlyComputed (implementation : Implementation p) : Prop :=
  ∀ {N : Nat} (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p),
    let result := run implementation (N := N) (designSpec.activationTrace .operational wires)
      signals.ptx_vld signals.ptx_port signals.ptx_d signals.ptx_c signals.prx_vld signals.prx_port signals.prx_d signals.prx_c signals.txc_vld signals.txc_seg_vld signals.txc_sop signals.txc_eop signals.txc_eop_bytes signals.txc_fcs_ctrl signals.rxc_vld signals.rxc_seg_vld signals.rxc_sop signals.rxc_eop signals.rxc_eop_bytes wires.rxStep wires.operationalActive
    let wires := withProducedWires wires result
    let state := withProducedState state result
    designSpec.WireHolds .ptxCols signals wires events state ∧
      designSpec.WireHolds .prxCols signals wires events state ∧
      designSpec.WireHolds .ptxFrames signals wires events state ∧
      designSpec.WireHolds .prxFrames signals wires events state ∧
      designSpec.WireHolds .txcSegs signals wires events state ∧
      designSpec.WireHolds .rxcSegs signals wires events state ∧
      designSpec.WireHolds .rxcPair signals wires events state ∧
      designSpec.WireHolds .prxBucket signals wires events state ∧
      designSpec.StateHolds .dbg signals wires events state

def Sound (implementation : Implementation p) : Prop :=
  ∀ {N : Nat} (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p) (cause : ErrorCause),
    let result := run implementation (N := N) (designSpec.activationTrace .operational wires)
      signals.ptx_vld signals.ptx_port signals.ptx_d signals.ptx_c signals.prx_vld signals.prx_port signals.prx_d signals.prx_c signals.txc_vld signals.txc_seg_vld signals.txc_sop signals.txc_eop signals.txc_eop_bytes signals.txc_fcs_ctrl signals.rxc_vld signals.rxc_seg_vld signals.rxc_sop signals.rxc_eop signals.rxc_eop_bytes wires.rxStep wires.operationalActive
    cause ∉ result.errors →
      ClausesForCauseHold cause p signals
        (withProducedWires wires result) events (withProducedState state result)

def Complete (implementation : Implementation p) : Prop :=
  ∀ {N : Nat} (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p) (cause : ErrorCause),
    let result := run implementation (N := N) (designSpec.activationTrace .operational wires)
      signals.ptx_vld signals.ptx_port signals.ptx_d signals.ptx_c signals.prx_vld signals.prx_port signals.prx_d signals.prx_c signals.txc_vld signals.txc_seg_vld signals.txc_sop signals.txc_eop signals.txc_eop_bytes signals.txc_fcs_ctrl signals.rxc_vld signals.rxc_seg_vld signals.rxc_sop signals.rxc_eop signals.rxc_eop_bytes wires.rxStep wires.operationalActive
    ClausesForCauseHold cause p signals
      (withProducedWires wires result) events (withProducedState state result) →
      cause ∉ result.errors

structure Correctness (implementation : Implementation p) : Prop where
  observe : CorrectlyComputed implementation
  sound : Sound implementation
  complete : Complete implementation

end mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.DebugMonitor
