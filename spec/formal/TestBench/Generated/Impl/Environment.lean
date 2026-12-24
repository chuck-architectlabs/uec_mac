import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.ActivationMonitor
import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.BoundaryMonitor
import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.TxModel
import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.RxModel
import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.DebugMonitor

/-! Generated formal testbench assembly. -/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.Environment

variable {N : Nat} {p : Params}

structure Result (N : Nat) (p : Params) where
  activationMonitor : ActivationMonitor.Result N p
  boundaryMonitor : BoundaryMonitor.Result N p
  txModel : TxModel.Result N p
  rxModel : RxModel.Result N p
  debugMonitor : DebugMonitor.Result N p

def Result.wires (result : Result N p) : Wires N p where
  operationalActive := result.activationMonitor.operationalActive
  resetActive := result.activationMonitor.resetActive
  cfg := result.boundaryMonitor.cfg
  txIn := result.txModel.txIn
  txStep := result.txModel.txStep
  rxIn := result.rxModel.rxIn
  rxStep := result.rxModel.rxStep
  ptxCols := result.debugMonitor.ptxCols
  prxCols := result.debugMonitor.prxCols
  ptxFrames := result.debugMonitor.ptxFrames
  prxFrames := result.debugMonitor.prxFrames
  txcSegs := result.debugMonitor.txcSegs
  rxcSegs := result.debugMonitor.rxcSegs
  rxcPair := result.debugMonitor.rxcPair
  prxBucket := result.debugMonitor.prxBucket

def Result.events (result : Result N p) : Events N p where
  txSop := result.boundaryMonitor.txSop
  ptxStart := result.boundaryMonitor.ptxStart
  prxStart := result.boundaryMonitor.prxStart
  rxcSop := result.boundaryMonitor.rxcSop
  ptxSlot := result.txModel.ptxSlot
  rxcSlot := result.rxModel.rxcSlot
  txBeat := result.txModel.txBeat
  txEop := result.txModel.txEop
  txFrame := result.txModel.txFrame
  txStart := result.txModel.txStart
  ptxSkip := result.txModel.ptxSkip
  ptxAnswer := result.txModel.ptxAnswer
  rxEnd := result.rxModel.rxEnd
  prxCycle := result.rxModel.prxCycle
  rxcBeat := result.rxModel.rxcBeat
  rxcEop := result.rxModel.rxcEop
  rxSopLatency := result.rxModel.rxSopLatency
  cfgMap := result.boundaryMonitor.cfgMap
  calendar := result.boundaryMonitor.calendar
  cfgChange := result.boundaryMonitor.cfgChange
  bpChange := result.boundaryMonitor.bpChange
  statTxw := result.boundaryMonitor.statTxw
  statTxr := result.boundaryMonitor.statTxr
  statRxd := result.boundaryMonitor.statRxd
  errTxw := result.boundaryMonitor.errTxw
  errTxr := result.boundaryMonitor.errTxr
  errRx := result.boundaryMonitor.errRx
  errCore := result.boundaryMonitor.errCore

def Result.state (result : Result N p) : State N p where
  tx := result.txModel.tx
  rx := result.rxModel.rx
  dbg := result.debugMonitor.dbg

def Result.errors (result : Result N p) : List ErrorCause :=
  result.activationMonitor.errors ++
    result.boundaryMonitor.errors ++
    result.txModel.errors ++
    result.rxModel.errors ++
    result.debugMonitor.errors

def Result.Passes (result : Result N p) : Prop :=
  result.errors = []

def run (p : Params) (signals : Signals N p) : Result N p :=
  let activationMonitor := ActivationMonitor.run
    (User.Impl.ActivationMonitor.implementation p) (fun _ => true)
    signals.rst_txc_n signals.rst_core_n
  let boundaryMonitor := BoundaryMonitor.run
    (User.Impl.BoundaryMonitor.implementation p) activationMonitor.operationalActive
    signals.cfg_port_en_tx signals.cfg_port_en_rx signals.cfg_port_rst signals.cfg_port_speed signals.cfg_tx_df_base signals.cfg_tx_df_size signals.cfg_stream_thres signals.cfg_bp_xoff_thres signals.cfg_bp_xon_thres signals.cfg_max_pkt_bytes signals.cfg_mac_sa signals.cfg_promisc signals.cfg_mc_rx_en signals.cfg_mc_list_vld signals.cfg_mc_list_addr signals.cfg_addr_check_en signals.cfg_drop_bad_sfd signals.cfg_drop_ctl signals.pcs_map_member signals.txc_vld signals.txc_port signals.txc_seg_vld signals.txc_sop signals.ptx_vld signals.ptx_port signals.ptx_d signals.ptx_c signals.prx_vld signals.prx_port signals.prx_d signals.prx_c signals.rxc_vld signals.rxc_port signals.rxc_seg_vld signals.rxc_sop signals.txc_bp signals.stat_txw_vld signals.stat_txw_port signals.stat_txw_kind signals.stat_txr_vld signals.stat_txr_port signals.stat_txr_kind signals.stat_txr_mc signals.stat_txr_bc signals.stat_rxd_vld signals.stat_rxd_port signals.stat_rxd_n_runt signals.stat_rxd_n_dis signals.err_txw_vld signals.err_txw_port signals.err_txw_code signals.err_txr_vld signals.err_txr_port signals.err_txr_code signals.err_rx_vld signals.err_rx_port signals.err_rx_code signals.err_core_vld signals.err_core_port signals.err_core_code signals.ptx_req_vld signals.ptx_req_port signals.rxc_eop signals.rxc_err_cause signals.stat_rx_vld signals.stat_rx_cause signals.stat_rxd_n_lost activationMonitor.operationalActive
  let txModel := TxModel.run
    (User.Impl.TxModel.implementation p) activationMonitor.operationalActive
    signals.txc_vld signals.txc_port signals.txc_seg_vld signals.txc_sop signals.txc_eop signals.txc_eop_bytes signals.txc_fcs_ctrl signals.txc_data signals.ram_we signals.ram_waddr signals.ram_wdata signals.ram_re signals.ram_raddr signals.ram_rdata signals.ram_uerr signals.ptx_vld signals.ptx_port signals.ptx_d signals.ptx_c signals.stat_txw_vld signals.stat_txw_port signals.stat_txw_kind signals.stat_txw_len signals.stat_txw_mc signals.stat_txw_bc signals.stat_txr_vld signals.stat_txr_port signals.stat_txr_kind signals.stat_txr_len signals.stat_txr_mc signals.stat_txr_bc signals.txc_bp signals.err_txw_vld signals.err_txw_port signals.err_txw_code signals.err_txr_vld signals.err_txr_port signals.err_txr_code signals.err_txr_addr signals.ptx_req_vld signals.ptx_req_port boundaryMonitor.cfg activationMonitor.operationalActive
  let rxModel := RxModel.run
    (User.Impl.RxModel.implementation p) activationMonitor.operationalActive
    signals.prx_vld signals.prx_port signals.prx_d signals.prx_c signals.rxc_vld signals.rxc_port signals.rxc_seg_vld signals.rxc_sop signals.rxc_eop signals.rxc_eop_bytes signals.rxc_data signals.rxc_eop_err signals.rxc_err_cause signals.stat_rx_vld signals.stat_rx_port signals.stat_rx_drop signals.stat_rx_len signals.stat_rx_mc signals.stat_rx_bc signals.stat_rx_ctl signals.stat_rx_cause signals.stat_rx_oor signals.stat_rxd_vld signals.stat_rxd_port signals.stat_rxd_n_runt signals.stat_rxd_n_dis signals.stat_rxd_n_lost signals.err_rx_vld signals.err_rx_port signals.err_rx_code signals.err_core_vld signals.err_core_port signals.err_core_code boundaryMonitor.cfg activationMonitor.operationalActive
  let debugMonitor := DebugMonitor.run
    (User.Impl.DebugMonitor.implementation p) activationMonitor.operationalActive
    signals.ptx_vld signals.ptx_port signals.ptx_d signals.ptx_c signals.prx_vld signals.prx_port signals.prx_d signals.prx_c signals.txc_vld signals.txc_seg_vld signals.txc_sop signals.txc_eop signals.txc_eop_bytes signals.txc_fcs_ctrl signals.rxc_vld signals.rxc_seg_vld signals.rxc_sop signals.rxc_eop signals.rxc_eop_bytes rxModel.rxStep activationMonitor.operationalActive
  {
    activationMonitor
    boundaryMonitor
    txModel
    rxModel
    debugMonitor
  }

end mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.Environment
