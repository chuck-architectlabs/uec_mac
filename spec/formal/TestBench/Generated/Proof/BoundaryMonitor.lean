import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.BoundaryMonitor

/-! Generated correctness obligations for `Component.boundaryMonitor`. -/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.BoundaryMonitor

open Generated.Impl.BoundaryMonitor

variable {N : Nat} {p : Params}

def ClausesForCauseHold (cause : ErrorCause) (p : Params)
    (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p) : Prop :=
  match cause with
  | .ptxRequest =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.ptxRequestsLegal
            p signals wires events state))
        signals wires events state
  | .ptxReqPort =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.ptxReqPortLegal
            p signals wires events state))
        signals wires events state
  | .prxCycle =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.prxCyclesLegal
            p signals wires events state))
        signals wires events state
  | .prxSlot =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.prxSlotPortLegal
            p signals wires events state))
        signals wires events state
  | .configChange =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.configQuasiStatic
            p signals wires events state))
        signals wires events state
  | .portMap =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.portMapLegal
            p signals wires events state))
        signals wires events state
  | .ptxAnswer =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.ptxAnswersRequests
            p signals wires events state))
        signals wires events state
  | .rxcEmptyBeat =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.rxcVldOnlySegments
            p signals wires events state))
        signals wires events state
  | .rxIntDrop =>
      designSpec.HoldsInDomain .operational
        (fun signals wires events state =>
          ((designSpec.clauses .operational).predicate Operational.Clause.rxNoIntDrop
            p signals wires events state))
        signals wires events state
  | _ => True

def CorrectlyComputed (implementation : Implementation p) : Prop :=
  ∀ {N : Nat} (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p),
    let result := run implementation (N := N) (designSpec.activationTrace .operational wires)
      signals.cfg_port_en_tx signals.cfg_port_en_rx signals.cfg_port_rst signals.cfg_port_speed signals.cfg_tx_df_base signals.cfg_tx_df_size signals.cfg_stream_thres signals.cfg_bp_xoff_thres signals.cfg_bp_xon_thres signals.cfg_max_pkt_bytes signals.cfg_mac_sa signals.cfg_promisc signals.cfg_mc_rx_en signals.cfg_mc_list_vld signals.cfg_mc_list_addr signals.cfg_addr_check_en signals.cfg_drop_bad_sfd signals.cfg_drop_ctl signals.pcs_map_member signals.txc_vld signals.txc_port signals.txc_seg_vld signals.txc_sop signals.ptx_vld signals.ptx_port signals.ptx_d signals.ptx_c signals.prx_vld signals.prx_port signals.prx_d signals.prx_c signals.rxc_vld signals.rxc_port signals.rxc_seg_vld signals.rxc_sop signals.txc_bp signals.stat_txw_vld signals.stat_txw_port signals.stat_txw_kind signals.stat_txr_vld signals.stat_txr_port signals.stat_txr_kind signals.stat_txr_mc signals.stat_txr_bc signals.stat_rxd_vld signals.stat_rxd_port signals.stat_rxd_n_runt signals.stat_rxd_n_dis signals.err_txw_vld signals.err_txw_port signals.err_txw_code signals.err_txr_vld signals.err_txr_port signals.err_txr_code signals.err_rx_vld signals.err_rx_port signals.err_rx_code signals.err_core_vld signals.err_core_port signals.err_core_code signals.ptx_req_vld signals.ptx_req_port signals.rxc_eop signals.rxc_err_cause signals.stat_rx_vld signals.stat_rx_cause signals.stat_rxd_n_lost wires.operationalActive
    let wires := withProducedWires wires result
    let events := withProducedEvents events result
    designSpec.WireHolds .cfg signals wires events state ∧
      designSpec.EventHolds .txSop signals wires events state ∧
      designSpec.EventHolds .ptxStart signals wires events state ∧
      designSpec.EventHolds .prxStart signals wires events state ∧
      designSpec.EventHolds .rxcSop signals wires events state ∧
      designSpec.EventHolds .cfgMap signals wires events state ∧
      designSpec.EventHolds .calendar signals wires events state ∧
      designSpec.EventHolds .cfgChange signals wires events state ∧
      designSpec.EventHolds .bpChange signals wires events state ∧
      designSpec.EventHolds .statTxw signals wires events state ∧
      designSpec.EventHolds .statTxr signals wires events state ∧
      designSpec.EventHolds .statRxd signals wires events state ∧
      designSpec.EventHolds .errTxw signals wires events state ∧
      designSpec.EventHolds .errTxr signals wires events state ∧
      designSpec.EventHolds .errRx signals wires events state ∧
      designSpec.EventHolds .errCore signals wires events state

def Sound (implementation : Implementation p) : Prop :=
  ∀ {N : Nat} (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p) (cause : ErrorCause),
    let result := run implementation (N := N) (designSpec.activationTrace .operational wires)
      signals.cfg_port_en_tx signals.cfg_port_en_rx signals.cfg_port_rst signals.cfg_port_speed signals.cfg_tx_df_base signals.cfg_tx_df_size signals.cfg_stream_thres signals.cfg_bp_xoff_thres signals.cfg_bp_xon_thres signals.cfg_max_pkt_bytes signals.cfg_mac_sa signals.cfg_promisc signals.cfg_mc_rx_en signals.cfg_mc_list_vld signals.cfg_mc_list_addr signals.cfg_addr_check_en signals.cfg_drop_bad_sfd signals.cfg_drop_ctl signals.pcs_map_member signals.txc_vld signals.txc_port signals.txc_seg_vld signals.txc_sop signals.ptx_vld signals.ptx_port signals.ptx_d signals.ptx_c signals.prx_vld signals.prx_port signals.prx_d signals.prx_c signals.rxc_vld signals.rxc_port signals.rxc_seg_vld signals.rxc_sop signals.txc_bp signals.stat_txw_vld signals.stat_txw_port signals.stat_txw_kind signals.stat_txr_vld signals.stat_txr_port signals.stat_txr_kind signals.stat_txr_mc signals.stat_txr_bc signals.stat_rxd_vld signals.stat_rxd_port signals.stat_rxd_n_runt signals.stat_rxd_n_dis signals.err_txw_vld signals.err_txw_port signals.err_txw_code signals.err_txr_vld signals.err_txr_port signals.err_txr_code signals.err_rx_vld signals.err_rx_port signals.err_rx_code signals.err_core_vld signals.err_core_port signals.err_core_code signals.ptx_req_vld signals.ptx_req_port signals.rxc_eop signals.rxc_err_cause signals.stat_rx_vld signals.stat_rx_cause signals.stat_rxd_n_lost wires.operationalActive
    cause ∉ result.errors →
      ClausesForCauseHold cause p signals
        (withProducedWires wires result) (withProducedEvents events result) state

def Complete (implementation : Implementation p) : Prop :=
  ∀ {N : Nat} (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p) (cause : ErrorCause),
    let result := run implementation (N := N) (designSpec.activationTrace .operational wires)
      signals.cfg_port_en_tx signals.cfg_port_en_rx signals.cfg_port_rst signals.cfg_port_speed signals.cfg_tx_df_base signals.cfg_tx_df_size signals.cfg_stream_thres signals.cfg_bp_xoff_thres signals.cfg_bp_xon_thres signals.cfg_max_pkt_bytes signals.cfg_mac_sa signals.cfg_promisc signals.cfg_mc_rx_en signals.cfg_mc_list_vld signals.cfg_mc_list_addr signals.cfg_addr_check_en signals.cfg_drop_bad_sfd signals.cfg_drop_ctl signals.pcs_map_member signals.txc_vld signals.txc_port signals.txc_seg_vld signals.txc_sop signals.ptx_vld signals.ptx_port signals.ptx_d signals.ptx_c signals.prx_vld signals.prx_port signals.prx_d signals.prx_c signals.rxc_vld signals.rxc_port signals.rxc_seg_vld signals.rxc_sop signals.txc_bp signals.stat_txw_vld signals.stat_txw_port signals.stat_txw_kind signals.stat_txr_vld signals.stat_txr_port signals.stat_txr_kind signals.stat_txr_mc signals.stat_txr_bc signals.stat_rxd_vld signals.stat_rxd_port signals.stat_rxd_n_runt signals.stat_rxd_n_dis signals.err_txw_vld signals.err_txw_port signals.err_txw_code signals.err_txr_vld signals.err_txr_port signals.err_txr_code signals.err_rx_vld signals.err_rx_port signals.err_rx_code signals.err_core_vld signals.err_core_port signals.err_core_code signals.ptx_req_vld signals.ptx_req_port signals.rxc_eop signals.rxc_err_cause signals.stat_rx_vld signals.stat_rx_cause signals.stat_rxd_n_lost wires.operationalActive
    ClausesForCauseHold cause p signals
      (withProducedWires wires result) (withProducedEvents events result) state →
      cause ∉ result.errors

structure Correctness (implementation : Implementation p) : Prop where
  observe : CorrectlyComputed implementation
  sound : Sound implementation
  complete : Complete implementation

end mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.BoundaryMonitor
