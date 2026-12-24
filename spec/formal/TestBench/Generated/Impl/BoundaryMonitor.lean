import mac_top_pack_unpack_pilot.spec.formal.Spec.TestBenchSpec
import Vera2.TestBench.Runtime

/-! Generated shell for `Component.boundaryMonitor`. -/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.BoundaryMonitor

variable {N : Nat} {p : Params}

structure CycleInput (p : Params) where
  cfg_port_en_tx : (index0 : Fin p.MAX_PORTS) → Bool
  cfg_port_en_rx : (index0 : Fin p.MAX_PORTS) → Bool
  cfg_port_rst : (index0 : Fin p.MAX_PORTS) → Bool
  cfg_port_speed : (index0 : Fin p.MAX_PORTS) → BitVec mac_top_pack_unpack_pilot.spec.formal.speedW
  cfg_tx_df_base : (index0 : Fin p.MAX_PORTS) → BitVec p.AW
  cfg_tx_df_size : (index0 : Fin p.MAX_PORTS) → BitVec p.SIZE_W
  cfg_stream_thres : (index0 : Fin p.MAX_PORTS) →
    BitVec mac_top_pack_unpack_pilot.spec.formal.cfgWordsW
  cfg_bp_xoff_thres : (index0 : Fin p.MAX_PORTS) →
    BitVec mac_top_pack_unpack_pilot.spec.formal.cfgWordsW
  cfg_bp_xon_thres : (index0 : Fin p.MAX_PORTS) →
    BitVec mac_top_pack_unpack_pilot.spec.formal.cfgWordsW
  cfg_max_pkt_bytes : (index0 : Fin p.MAX_PORTS) → BitVec mac_top_pack_unpack_pilot.spec.formal.lenW
  cfg_mac_sa : (index0 : Fin p.MAX_PORTS) → BitVec 48
  cfg_promisc : (index0 : Fin p.MAX_PORTS) → Bool
  cfg_mc_rx_en : (index0 : Fin p.MAX_PORTS) → Bool
  cfg_mc_list_vld : (index0 : Fin p.MAX_PORTS) → BitVec p.MC_LIST_N
  cfg_mc_list_addr : (index0 : Fin p.MAX_PORTS) → Vector (BitVec 48) p.MC_LIST_N
  cfg_addr_check_en : (index0 : Fin p.MAX_PORTS) → Bool
  cfg_drop_bad_sfd : (index0 : Fin p.MAX_PORTS) → Bool
  cfg_drop_ctl : (index0 : Fin p.MAX_PORTS) → Bool
  pcs_map_member : (index0 : Fin p.MAX_PORTS) → Bool
  txc_vld : Bool
  txc_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  txc_seg_vld : BitVec p.NUM_SEG
  txc_sop : BitVec p.NUM_SEG
  ptx_vld : Bool
  ptx_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  ptx_d : Vector (BitVec 64) p.OUT_N
  ptx_c : Vector (BitVec 8) p.OUT_N
  prx_vld : Bool
  prx_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  prx_d : Vector (BitVec 64) p.OUT_N
  prx_c : Vector (BitVec 8) p.OUT_N
  rxc_vld : Bool
  rxc_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  rxc_seg_vld : BitVec p.NUM_SEG
  rxc_sop : BitVec p.NUM_SEG
  txc_bp : BitVec p.MAX_PORTS
  stat_txw_vld : BitVec mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes
  stat_txw_port :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes
  stat_txw_kind : Vector (BitVec 3) mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes
  stat_txr_vld : BitVec mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes
  stat_txr_port :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes
  stat_txr_kind : Vector (BitVec 2) mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes
  stat_txr_mc : BitVec mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes
  stat_txr_bc : BitVec mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes
  stat_rxd_vld : Bool
  stat_rxd_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  stat_rxd_n_runt : BitVec mac_top_pack_unpack_pilot.spec.formal.rxdCountW
  stat_rxd_n_dis : BitVec mac_top_pack_unpack_pilot.spec.formal.rxdCountW
  err_txw_vld : Bool
  err_txw_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  err_txw_code : BitVec mac_top_pack_unpack_pilot.spec.formal.errTxW
  err_txr_vld : BitVec mac_top_pack_unpack_pilot.spec.formal.errTxRdLanes
  err_txr_port :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.errTxRdLanes
  err_txr_code :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.errTxW) mac_top_pack_unpack_pilot.spec.formal.errTxRdLanes
  err_rx_vld : BitVec mac_top_pack_unpack_pilot.spec.formal.errRxLanes
  err_rx_port :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.errRxLanes
  err_rx_code :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.errRxW) mac_top_pack_unpack_pilot.spec.formal.errRxLanes
  err_core_vld : Bool
  err_core_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  err_core_code : BitVec mac_top_pack_unpack_pilot.spec.formal.errRxW
  ptx_req_vld : Bool
  ptx_req_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  rxc_eop : BitVec p.NUM_SEG
  rxc_err_cause : Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.causeW) p.NUM_SEG
  stat_rx_vld : BitVec mac_top_pack_unpack_pilot.spec.formal.statRxLanes
  stat_rx_cause :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.causeW) mac_top_pack_unpack_pilot.spec.formal.statRxLanes
  stat_rxd_n_lost : BitVec mac_top_pack_unpack_pilot.spec.formal.rxdCountW
  operationalActive : Bool

structure Produced (p : Params) where
  cfg : List mac_top_pack_unpack_pilot.spec.formal.PortCfg
  txSop : Option (BitVec mac_top_pack_unpack_pilot.spec.formal.portW)
  ptxStart : Option (BitVec mac_top_pack_unpack_pilot.spec.formal.portW)
  prxStart : Option (BitVec mac_top_pack_unpack_pilot.spec.formal.portW)
  rxcSop : Option (BitVec mac_top_pack_unpack_pilot.spec.formal.portW)
  cfgMap : Option mac_top_pack_unpack_pilot.spec.formal.CfgMapCov
  calendar : Option mac_top_pack_unpack_pilot.spec.formal.CalendarCov
  cfgChange : (index0 : Fin p.MAX_PORTS) → Option mac_top_pack_unpack_pilot.spec.formal.CfgChangeCov
  bpChange : (index0 : Fin p.MAX_PORTS) → Option mac_top_pack_unpack_pilot.spec.formal.BpCov
  statTxw : (index0 : Fin mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes) →
    Option mac_top_pack_unpack_pilot.spec.formal.StatTxCov
  statTxr : (index0 : Fin mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes) →
    Option mac_top_pack_unpack_pilot.spec.formal.StatTxCov
  statRxd : Option mac_top_pack_unpack_pilot.spec.formal.StatRxdCov
  errTxw : Option mac_top_pack_unpack_pilot.spec.formal.ErrTxCov
  errTxr : (index0 : Fin mac_top_pack_unpack_pilot.spec.formal.errTxRdLanes) →
    Option mac_top_pack_unpack_pilot.spec.formal.ErrTxCov
  errRx : (index0 : Fin mac_top_pack_unpack_pilot.spec.formal.errRxLanes) →
    Option mac_top_pack_unpack_pilot.spec.formal.ErrRxCov
  errCore : Option mac_top_pack_unpack_pilot.spec.formal.ErrRxCov

abbrev Implementation (p : Params) :=
  Vera.TestBench.Implementation (CycleInput p) (Produced p) ErrorCause

abbrev Result (N : Nat) (p : Params) :=
  Vera.TestBench.Result N (Produced p) ErrorCause

def run (implementation : Implementation p) {N : Nat}
    (active : Temporal.Trace N Bool)
    (cfg_port_en_tx : (index0 : Fin p.MAX_PORTS) → Temporal.Trace N Bool)
    (cfg_port_en_rx : (index0 : Fin p.MAX_PORTS) → Temporal.Trace N Bool)
    (cfg_port_rst : (index0 : Fin p.MAX_PORTS) → Temporal.Trace N Bool)
    (cfg_port_speed : (index0 : Fin p.MAX_PORTS) →
      Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.speedW))
    (cfg_tx_df_base : (index0 : Fin p.MAX_PORTS) →
      Temporal.Trace N (BitVec p.AW))
    (cfg_tx_df_size : (index0 : Fin p.MAX_PORTS) →
      Temporal.Trace N (BitVec p.SIZE_W))
    (cfg_stream_thres : (index0 : Fin p.MAX_PORTS) →
      Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.cfgWordsW))
    (cfg_bp_xoff_thres : (index0 : Fin p.MAX_PORTS) →
      Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.cfgWordsW))
    (cfg_bp_xon_thres : (index0 : Fin p.MAX_PORTS) →
      Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.cfgWordsW))
    (cfg_max_pkt_bytes : (index0 : Fin p.MAX_PORTS) →
      Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.lenW))
    (cfg_mac_sa : (index0 : Fin p.MAX_PORTS) → Temporal.Trace N (BitVec 48))
    (cfg_promisc : (index0 : Fin p.MAX_PORTS) → Temporal.Trace N Bool)
    (cfg_mc_rx_en : (index0 : Fin p.MAX_PORTS) → Temporal.Trace N Bool)
    (cfg_mc_list_vld : (index0 : Fin p.MAX_PORTS) →
      Temporal.Trace N (BitVec p.MC_LIST_N))
    (cfg_mc_list_addr : (index0 : Fin p.MAX_PORTS) →
      Temporal.Trace N (Vector (BitVec 48) p.MC_LIST_N))
    (cfg_addr_check_en : (index0 : Fin p.MAX_PORTS) → Temporal.Trace N Bool)
    (cfg_drop_bad_sfd : (index0 : Fin p.MAX_PORTS) → Temporal.Trace N Bool)
    (cfg_drop_ctl : (index0 : Fin p.MAX_PORTS) → Temporal.Trace N Bool)
    (pcs_map_member : (index0 : Fin p.MAX_PORTS) → Temporal.Trace N Bool)
    (txc_vld : Temporal.Trace N Bool)
    (txc_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (txc_seg_vld : Temporal.Trace N (BitVec p.NUM_SEG))
    (txc_sop : Temporal.Trace N (BitVec p.NUM_SEG))
    (ptx_vld : Temporal.Trace N Bool)
    (ptx_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (ptx_d : Temporal.Trace N (Vector (BitVec 64) p.OUT_N))
    (ptx_c : Temporal.Trace N (Vector (BitVec 8) p.OUT_N))
    (prx_vld : Temporal.Trace N Bool)
    (prx_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (prx_d : Temporal.Trace N (Vector (BitVec 64) p.OUT_N))
    (prx_c : Temporal.Trace N (Vector (BitVec 8) p.OUT_N))
    (rxc_vld : Temporal.Trace N Bool)
    (rxc_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (rxc_seg_vld : Temporal.Trace N (BitVec p.NUM_SEG))
    (rxc_sop : Temporal.Trace N (BitVec p.NUM_SEG))
    (txc_bp : Temporal.Trace N (BitVec p.MAX_PORTS))
    (stat_txw_vld : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes))
    (stat_txw_port :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes))
    (stat_txw_kind :
      Temporal.Trace N (Vector (BitVec 3) mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes))
    (stat_txr_vld : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes))
    (stat_txr_port :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes))
    (stat_txr_kind :
      Temporal.Trace N (Vector (BitVec 2) mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes))
    (stat_txr_mc : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes))
    (stat_txr_bc : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes))
    (stat_rxd_vld : Temporal.Trace N Bool)
    (stat_rxd_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (stat_rxd_n_runt : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.rxdCountW))
    (stat_rxd_n_dis : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.rxdCountW))
    (err_txw_vld : Temporal.Trace N Bool)
    (err_txw_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (err_txw_code : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.errTxW))
    (err_txr_vld : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.errTxRdLanes))
    (err_txr_port :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.errTxRdLanes))
    (err_txr_code :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.errTxW) mac_top_pack_unpack_pilot.spec.formal.errTxRdLanes))
    (err_rx_vld : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.errRxLanes))
    (err_rx_port :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.errRxLanes))
    (err_rx_code :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.errRxW) mac_top_pack_unpack_pilot.spec.formal.errRxLanes))
    (err_core_vld : Temporal.Trace N Bool)
    (err_core_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (err_core_code : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.errRxW))
    (ptx_req_vld : Temporal.Trace N Bool)
    (ptx_req_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (rxc_eop : Temporal.Trace N (BitVec p.NUM_SEG))
    (rxc_err_cause :
      Temporal.Trace N (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.causeW) p.NUM_SEG))
    (stat_rx_vld : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statRxLanes))
    (stat_rx_cause :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.causeW) mac_top_pack_unpack_pilot.spec.formal.statRxLanes))
    (stat_rxd_n_lost : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.rxdCountW))
    (operationalActive : Temporal.Trace N Bool) :
    Result N p :=
  Vera.TestBench.run implementation false active fun n =>
    {
      cfg_port_en_tx := fun index0 => cfg_port_en_tx index0 n
      cfg_port_en_rx := fun index0 => cfg_port_en_rx index0 n
      cfg_port_rst := fun index0 => cfg_port_rst index0 n
      cfg_port_speed := fun index0 => cfg_port_speed index0 n
      cfg_tx_df_base := fun index0 => cfg_tx_df_base index0 n
      cfg_tx_df_size := fun index0 => cfg_tx_df_size index0 n
      cfg_stream_thres := fun index0 => cfg_stream_thres index0 n
      cfg_bp_xoff_thres := fun index0 => cfg_bp_xoff_thres index0 n
      cfg_bp_xon_thres := fun index0 => cfg_bp_xon_thres index0 n
      cfg_max_pkt_bytes := fun index0 => cfg_max_pkt_bytes index0 n
      cfg_mac_sa := fun index0 => cfg_mac_sa index0 n
      cfg_promisc := fun index0 => cfg_promisc index0 n
      cfg_mc_rx_en := fun index0 => cfg_mc_rx_en index0 n
      cfg_mc_list_vld := fun index0 => cfg_mc_list_vld index0 n
      cfg_mc_list_addr := fun index0 => cfg_mc_list_addr index0 n
      cfg_addr_check_en := fun index0 => cfg_addr_check_en index0 n
      cfg_drop_bad_sfd := fun index0 => cfg_drop_bad_sfd index0 n
      cfg_drop_ctl := fun index0 => cfg_drop_ctl index0 n
      pcs_map_member := fun index0 => pcs_map_member index0 n
      txc_vld := txc_vld n
      txc_port := txc_port n
      txc_seg_vld := txc_seg_vld n
      txc_sop := txc_sop n
      ptx_vld := ptx_vld n
      ptx_port := ptx_port n
      ptx_d := ptx_d n
      ptx_c := ptx_c n
      prx_vld := prx_vld n
      prx_port := prx_port n
      prx_d := prx_d n
      prx_c := prx_c n
      rxc_vld := rxc_vld n
      rxc_port := rxc_port n
      rxc_seg_vld := rxc_seg_vld n
      rxc_sop := rxc_sop n
      txc_bp := txc_bp n
      stat_txw_vld := stat_txw_vld n
      stat_txw_port := stat_txw_port n
      stat_txw_kind := stat_txw_kind n
      stat_txr_vld := stat_txr_vld n
      stat_txr_port := stat_txr_port n
      stat_txr_kind := stat_txr_kind n
      stat_txr_mc := stat_txr_mc n
      stat_txr_bc := stat_txr_bc n
      stat_rxd_vld := stat_rxd_vld n
      stat_rxd_port := stat_rxd_port n
      stat_rxd_n_runt := stat_rxd_n_runt n
      stat_rxd_n_dis := stat_rxd_n_dis n
      err_txw_vld := err_txw_vld n
      err_txw_port := err_txw_port n
      err_txw_code := err_txw_code n
      err_txr_vld := err_txr_vld n
      err_txr_port := err_txr_port n
      err_txr_code := err_txr_code n
      err_rx_vld := err_rx_vld n
      err_rx_port := err_rx_port n
      err_rx_code := err_rx_code n
      err_core_vld := err_core_vld n
      err_core_port := err_core_port n
      err_core_code := err_core_code n
      ptx_req_vld := ptx_req_vld n
      ptx_req_port := ptx_req_port n
      rxc_eop := rxc_eop n
      rxc_err_cause := rxc_err_cause n
      stat_rx_vld := stat_rx_vld n
      stat_rx_cause := stat_rx_cause n
      stat_rxd_n_lost := stat_rxd_n_lost n
      operationalActive := operationalActive n
    }

def Result.cfg (result : Result N p) :
    Temporal.Trace N (List mac_top_pack_unpack_pilot.spec.formal.PortCfg) :=
  fun n => (result.output n).cfg

def Result.txSop (result : Result N p) :
    Temporal.EventTrace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) :=
  fun n => (result.output n).txSop

def Result.ptxStart (result : Result N p) :
    Temporal.EventTrace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) :=
  fun n => (result.output n).ptxStart

def Result.prxStart (result : Result N p) :
    Temporal.EventTrace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) :=
  fun n => (result.output n).prxStart

def Result.rxcSop (result : Result N p) :
    Temporal.EventTrace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) :=
  fun n => (result.output n).rxcSop

def Result.cfgMap (result : Result N p) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.CfgMapCov :=
  fun n => (result.output n).cfgMap

def Result.calendar (result : Result N p) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.CalendarCov :=
  fun n => (result.output n).calendar

def Result.cfgChange (result : Result N p) (index0 : Fin p.MAX_PORTS) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.CfgChangeCov :=
  fun n => (result.output n).cfgChange index0

def Result.bpChange (result : Result N p) (index0 : Fin p.MAX_PORTS) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.BpCov :=
  fun n => (result.output n).bpChange index0

def Result.statTxw (result : Result N p) (index0 : Fin mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.StatTxCov :=
  fun n => (result.output n).statTxw index0

def Result.statTxr (result : Result N p) (index0 : Fin mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.StatTxCov :=
  fun n => (result.output n).statTxr index0

def Result.statRxd (result : Result N p) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.StatRxdCov :=
  fun n => (result.output n).statRxd

def Result.errTxw (result : Result N p) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.ErrTxCov :=
  fun n => (result.output n).errTxw

def Result.errTxr (result : Result N p) (index0 : Fin mac_top_pack_unpack_pilot.spec.formal.errTxRdLanes) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.ErrTxCov :=
  fun n => (result.output n).errTxr index0

def Result.errRx (result : Result N p) (index0 : Fin mac_top_pack_unpack_pilot.spec.formal.errRxLanes) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.ErrRxCov :=
  fun n => (result.output n).errRx index0

def Result.errCore (result : Result N p) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.ErrRxCov :=
  fun n => (result.output n).errCore

def withProducedWires (wires : Wires N p) (result : Result N p) :
    Wires N p :=
  { wires with cfg := result.cfg }

def withProducedEvents (events : Events N p) (result : Result N p) :
    Events N p :=
  { events with
    txSop := result.txSop
    ptxStart := result.ptxStart
    prxStart := result.prxStart
    rxcSop := result.rxcSop
    cfgMap := result.cfgMap
    calendar := result.calendar
    cfgChange := result.cfgChange
    bpChange := result.bpChange
    statTxw := result.statTxw
    statTxr := result.statTxr
    statRxd := result.statRxd
    errTxw := result.errTxw
    errTxr := result.errTxr
    errRx := result.errRx
    errCore := result.errCore }

end mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.BoundaryMonitor
