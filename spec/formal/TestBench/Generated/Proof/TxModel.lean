import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.TxModel

/-! Generated correctness obligations for `Component.txModel`. -/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.TxModel

open Generated.Impl.TxModel

variable {N : Nat} {p : Params}

def ClausesForCauseHold (cause : ErrorCause) (p : Params)
    (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p) : Prop :=
  match cause with
  | .clientBeat =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.clientBeatsLegal
            p signals wires events state))
        signals wires events state
  | .clientOverflow =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.clientBeatsFitRegion
            p signals wires events state))
        signals wires events state
  | .ramReturn =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.ramReturnsWritten
            p signals wires events state))
        signals wires events state
  | .txEnableChange =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.txEnableChangesWhenDrained
            p signals wires events state))
        signals wires events state
  | .ramWrite =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.ramWritesMatchBeats
            p signals wires events state))
        signals wires events state
  | .txOverflow =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.txOverflowOnlyBeyondA2
            p signals wires events state))
        signals wires events state
  | .ramRead =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.ramReadsInOrder
            p signals wires events state))
        signals wires events state
  | .ramReadPort =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.ramReadsOnePort
            p signals wires events state))
        signals wires events state
  | .ptxEncoding =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.ptxColumnsEncoded
            p signals wires events state))
        signals wires events state
  | .ptxGap =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.ptxGapsFollowDic
            p signals wires events state))
        signals wires events state
  | .ptxStart =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.ptxFramesStartSendable
            p signals wires events state))
        signals wires events state
  | .ptxFrame =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.ptxFramesMatchPackets
            p signals wires events state))
        signals wires events state
  | .ptxFrameLength =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.ptxFrameLengthLegal
            p signals wires events state))
        signals wires events state
  | .ptxUnderrun =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.ptxUnderrunLegal
            p signals wires events state))
        signals wires events state
  | .txIncomplete =>
      designSpec.HoldsInDomainEnding .operational
        (fun endsTrace signals wires events state =>
          endsTrace = true →
          ((designSpec.clauses .operational).predicate Operational.Clause.txFramesComplete
            p signals wires events state))
        signals wires events state
  | .statTxEvent =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.statTxEventsLegal
            p signals wires events state))
        signals wires events state
  | .statTxMismatch =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.statTxEventsMatch
            p signals wires events state))
        signals wires events state
  | .statTxIncomplete =>
      designSpec.HoldsInDomainEnding .operational
        (fun endsTrace signals wires events state =>
          endsTrace = true →
          ((designSpec.clauses .operational).predicate Operational.Clause.statTxEventsComplete
            p signals wires events state))
        signals wires events state
  | .errTxEvent =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.errTxEventsLegal
            p signals wires events state))
        signals wires events state
  | .errTxMismatch =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.errTxEventsMatch
            p signals wires events state))
        signals wires events state
  | .errTxIncomplete =>
      designSpec.HoldsInDomainEnding .operational
        (fun endsTrace signals wires events state =>
          endsTrace = true →
          ((designSpec.clauses .operational).predicate Operational.Clause.errTxEventsComplete
            p signals wires events state))
        signals wires events state
  | _ => True

def CorrectlyComputed (implementation : Implementation p) : Prop :=
  ∀ {N : Nat} (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p),
    let result := run implementation (N := N) (designSpec.activationTrace .operational wires)
      signals.txc_vld signals.txc_port signals.txc_seg_vld signals.txc_sop signals.txc_eop signals.txc_eop_bytes signals.txc_fcs_ctrl signals.txc_data signals.ram_we signals.ram_waddr signals.ram_wdata signals.ram_re signals.ram_raddr signals.ram_rdata signals.ram_uerr signals.ptx_vld signals.ptx_port signals.ptx_d signals.ptx_c signals.stat_txw_vld signals.stat_txw_port signals.stat_txw_kind signals.stat_txw_len signals.stat_txw_mc signals.stat_txw_bc signals.stat_txr_vld signals.stat_txr_port signals.stat_txr_kind signals.stat_txr_len signals.stat_txr_mc signals.stat_txr_bc signals.txc_bp signals.err_txw_vld signals.err_txw_port signals.err_txw_code signals.err_txr_vld signals.err_txr_port signals.err_txr_code signals.err_txr_addr signals.ptx_req_vld signals.ptx_req_port wires.cfg wires.operationalActive
    let wires := withProducedWires wires result
    let events := withProducedEvents events result
    let state := withProducedState state result
    designSpec.WireHolds .txIn signals wires events state ∧
      designSpec.WireHolds .txStep signals wires events state ∧
      designSpec.EventHolds .ptxSlot signals wires events state ∧
      designSpec.EventHolds .txBeat signals wires events state ∧
      designSpec.EventHolds .txEop signals wires events state ∧
      designSpec.EventHolds .txFrame signals wires events state ∧
      designSpec.EventHolds .txStart signals wires events state ∧
      designSpec.EventHolds .ptxSkip signals wires events state ∧
      designSpec.EventHolds .ptxAnswer signals wires events state ∧
      designSpec.StateHolds .tx signals wires events state

def Sound (implementation : Implementation p) : Prop :=
  ∀ {N : Nat} (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p) (cause : ErrorCause),
    let result := run implementation (N := N) (designSpec.activationTrace .operational wires)
      signals.txc_vld signals.txc_port signals.txc_seg_vld signals.txc_sop signals.txc_eop signals.txc_eop_bytes signals.txc_fcs_ctrl signals.txc_data signals.ram_we signals.ram_waddr signals.ram_wdata signals.ram_re signals.ram_raddr signals.ram_rdata signals.ram_uerr signals.ptx_vld signals.ptx_port signals.ptx_d signals.ptx_c signals.stat_txw_vld signals.stat_txw_port signals.stat_txw_kind signals.stat_txw_len signals.stat_txw_mc signals.stat_txw_bc signals.stat_txr_vld signals.stat_txr_port signals.stat_txr_kind signals.stat_txr_len signals.stat_txr_mc signals.stat_txr_bc signals.txc_bp signals.err_txw_vld signals.err_txw_port signals.err_txw_code signals.err_txr_vld signals.err_txr_port signals.err_txr_code signals.err_txr_addr signals.ptx_req_vld signals.ptx_req_port wires.cfg wires.operationalActive
    cause ∉ result.errors →
      ClausesForCauseHold cause p signals
        (withProducedWires wires result) (withProducedEvents events result) (withProducedState state result)

def Complete (implementation : Implementation p) : Prop :=
  ∀ {N : Nat} (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p) (cause : ErrorCause),
    let result := run implementation (N := N) (designSpec.activationTrace .operational wires)
      signals.txc_vld signals.txc_port signals.txc_seg_vld signals.txc_sop signals.txc_eop signals.txc_eop_bytes signals.txc_fcs_ctrl signals.txc_data signals.ram_we signals.ram_waddr signals.ram_wdata signals.ram_re signals.ram_raddr signals.ram_rdata signals.ram_uerr signals.ptx_vld signals.ptx_port signals.ptx_d signals.ptx_c signals.stat_txw_vld signals.stat_txw_port signals.stat_txw_kind signals.stat_txw_len signals.stat_txw_mc signals.stat_txw_bc signals.stat_txr_vld signals.stat_txr_port signals.stat_txr_kind signals.stat_txr_len signals.stat_txr_mc signals.stat_txr_bc signals.txc_bp signals.err_txw_vld signals.err_txw_port signals.err_txw_code signals.err_txr_vld signals.err_txr_port signals.err_txr_code signals.err_txr_addr signals.ptx_req_vld signals.ptx_req_port wires.cfg wires.operationalActive
    ClausesForCauseHold cause p signals
      (withProducedWires wires result) (withProducedEvents events result) (withProducedState state result) →
      cause ∉ result.errors

structure Correctness (implementation : Implementation p) : Prop where
  observe : CorrectlyComputed implementation
  sound : Sound implementation
  complete : Complete implementation

end mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.TxModel
