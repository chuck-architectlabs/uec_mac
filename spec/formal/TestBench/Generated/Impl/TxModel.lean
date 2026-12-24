import mac_top_pack_unpack_pilot.spec.formal.Spec.TestBenchSpec
import Vera2.TestBench.Runtime

/-! Generated shell for `Component.txModel`. -/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.TxModel

variable {N : Nat} {p : Params}

structure CycleInput (p : Params) where
  txc_vld : Bool
  txc_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  txc_seg_vld : BitVec p.NUM_SEG
  txc_sop : BitVec p.NUM_SEG
  txc_eop : BitVec p.NUM_SEG
  txc_eop_bytes : Vector (BitVec p.EOP_BYTES_W) p.NUM_SEG
  txc_fcs_ctrl : Vector (BitVec 2) p.NUM_SEG
  txc_data : Vector (BitVec 64) p.IN_W
  ram_we : BitVec p.IN_W
  ram_waddr : Vector (BitVec p.AW) p.IN_W
  ram_wdata : Vector (BitVec 64) p.IN_W
  ram_re : BitVec p.IN_W
  ram_raddr : Vector (BitVec p.AW) p.IN_W
  ram_rdata : Vector (BitVec 64) p.IN_W
  ram_uerr : BitVec p.IN_W
  ptx_vld : Bool
  ptx_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  ptx_d : Vector (BitVec 64) p.OUT_N
  ptx_c : Vector (BitVec 8) p.OUT_N
  stat_txw_vld : BitVec mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes
  stat_txw_port :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes
  stat_txw_kind : Vector (BitVec 3) mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes
  stat_txw_len :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.lenW) mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes
  stat_txw_mc : BitVec mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes
  stat_txw_bc : BitVec mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes
  stat_txr_vld : BitVec mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes
  stat_txr_port :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes
  stat_txr_kind : Vector (BitVec 2) mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes
  stat_txr_len :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.lenW) mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes
  stat_txr_mc : BitVec mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes
  stat_txr_bc : BitVec mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes
  txc_bp : BitVec p.MAX_PORTS
  err_txw_vld : Bool
  err_txw_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  err_txw_code : BitVec mac_top_pack_unpack_pilot.spec.formal.errTxW
  err_txr_vld : BitVec mac_top_pack_unpack_pilot.spec.formal.errTxRdLanes
  err_txr_port :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.errTxRdLanes
  err_txr_code :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.errTxW) mac_top_pack_unpack_pilot.spec.formal.errTxRdLanes
  err_txr_addr :
    Vector (BitVec (p.AW + p.BANK_W)) mac_top_pack_unpack_pilot.spec.formal.errTxRdLanes
  ptx_req_vld : Bool
  ptx_req_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  cfg : List mac_top_pack_unpack_pilot.spec.formal.PortCfg
  operationalActive : Bool

structure Produced (p : Params) where
  txIn : mac_top_pack_unpack_pilot.spec.formal.TxIn
  txStep : mac_top_pack_unpack_pilot.spec.formal.TxStep
  ptxSlot : Option mac_top_pack_unpack_pilot.spec.formal.PtxSlotUse
  txBeat : Option mac_top_pack_unpack_pilot.spec.formal.BeatCov
  txEop : (index0 : Fin 2) → Option mac_top_pack_unpack_pilot.spec.formal.EopCov
  txFrame : (index0 : Fin 2) → Option mac_top_pack_unpack_pilot.spec.formal.TxFrameCov
  txStart : (index0 : Fin 2) → Option mac_top_pack_unpack_pilot.spec.formal.TxStartCov
  ptxSkip : Option mac_top_pack_unpack_pilot.spec.formal.PtxSkipCov
  ptxAnswer : Option mac_top_pack_unpack_pilot.spec.formal.PtxAnswerCov
  tx : mac_top_pack_unpack_pilot.spec.formal.TxState

abbrev Implementation (p : Params) :=
  Vera.TestBench.Implementation (CycleInput p) (Produced p) ErrorCause

abbrev Result (N : Nat) (p : Params) :=
  Vera.TestBench.Result N (Produced p) ErrorCause

def run (implementation : Implementation p) {N : Nat}
    (active : Temporal.Trace N Bool)
    (txc_vld : Temporal.Trace N Bool)
    (txc_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (txc_seg_vld : Temporal.Trace N (BitVec p.NUM_SEG))
    (txc_sop : Temporal.Trace N (BitVec p.NUM_SEG))
    (txc_eop : Temporal.Trace N (BitVec p.NUM_SEG))
    (txc_eop_bytes : Temporal.Trace N (Vector (BitVec p.EOP_BYTES_W) p.NUM_SEG))
    (txc_fcs_ctrl : Temporal.Trace N (Vector (BitVec 2) p.NUM_SEG))
    (txc_data : Temporal.Trace N (Vector (BitVec 64) p.IN_W))
    (ram_we : Temporal.Trace N (BitVec p.IN_W))
    (ram_waddr : Temporal.Trace N (Vector (BitVec p.AW) p.IN_W))
    (ram_wdata : Temporal.Trace N (Vector (BitVec 64) p.IN_W))
    (ram_re : Temporal.Trace N (BitVec p.IN_W))
    (ram_raddr : Temporal.Trace N (Vector (BitVec p.AW) p.IN_W))
    (ram_rdata : Temporal.Trace N (Vector (BitVec 64) p.IN_W))
    (ram_uerr : Temporal.Trace N (BitVec p.IN_W))
    (ptx_vld : Temporal.Trace N Bool)
    (ptx_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (ptx_d : Temporal.Trace N (Vector (BitVec 64) p.OUT_N))
    (ptx_c : Temporal.Trace N (Vector (BitVec 8) p.OUT_N))
    (stat_txw_vld : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes))
    (stat_txw_port :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes))
    (stat_txw_kind :
      Temporal.Trace N (Vector (BitVec 3) mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes))
    (stat_txw_len :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.lenW) mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes))
    (stat_txw_mc : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes))
    (stat_txw_bc : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statTxWrLanes))
    (stat_txr_vld : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes))
    (stat_txr_port :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes))
    (stat_txr_kind :
      Temporal.Trace N (Vector (BitVec 2) mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes))
    (stat_txr_len :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.lenW) mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes))
    (stat_txr_mc : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes))
    (stat_txr_bc : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statTxRdLanes))
    (txc_bp : Temporal.Trace N (BitVec p.MAX_PORTS))
    (err_txw_vld : Temporal.Trace N Bool)
    (err_txw_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (err_txw_code : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.errTxW))
    (err_txr_vld : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.errTxRdLanes))
    (err_txr_port :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.errTxRdLanes))
    (err_txr_code :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.errTxW) mac_top_pack_unpack_pilot.spec.formal.errTxRdLanes))
    (err_txr_addr :
      Temporal.Trace N (Vector (BitVec (p.AW + p.BANK_W)) mac_top_pack_unpack_pilot.spec.formal.errTxRdLanes))
    (ptx_req_vld : Temporal.Trace N Bool)
    (ptx_req_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (cfg : Temporal.Trace N (List mac_top_pack_unpack_pilot.spec.formal.PortCfg))
    (operationalActive : Temporal.Trace N Bool) :
    Result N p :=
  Vera.TestBench.run implementation false active fun n =>
    {
      txc_vld := txc_vld n
      txc_port := txc_port n
      txc_seg_vld := txc_seg_vld n
      txc_sop := txc_sop n
      txc_eop := txc_eop n
      txc_eop_bytes := txc_eop_bytes n
      txc_fcs_ctrl := txc_fcs_ctrl n
      txc_data := txc_data n
      ram_we := ram_we n
      ram_waddr := ram_waddr n
      ram_wdata := ram_wdata n
      ram_re := ram_re n
      ram_raddr := ram_raddr n
      ram_rdata := ram_rdata n
      ram_uerr := ram_uerr n
      ptx_vld := ptx_vld n
      ptx_port := ptx_port n
      ptx_d := ptx_d n
      ptx_c := ptx_c n
      stat_txw_vld := stat_txw_vld n
      stat_txw_port := stat_txw_port n
      stat_txw_kind := stat_txw_kind n
      stat_txw_len := stat_txw_len n
      stat_txw_mc := stat_txw_mc n
      stat_txw_bc := stat_txw_bc n
      stat_txr_vld := stat_txr_vld n
      stat_txr_port := stat_txr_port n
      stat_txr_kind := stat_txr_kind n
      stat_txr_len := stat_txr_len n
      stat_txr_mc := stat_txr_mc n
      stat_txr_bc := stat_txr_bc n
      txc_bp := txc_bp n
      err_txw_vld := err_txw_vld n
      err_txw_port := err_txw_port n
      err_txw_code := err_txw_code n
      err_txr_vld := err_txr_vld n
      err_txr_port := err_txr_port n
      err_txr_code := err_txr_code n
      err_txr_addr := err_txr_addr n
      ptx_req_vld := ptx_req_vld n
      ptx_req_port := ptx_req_port n
      cfg := cfg n
      operationalActive := operationalActive n
    }

def Result.txIn (result : Result N p) :
    Temporal.Trace N mac_top_pack_unpack_pilot.spec.formal.TxIn :=
  fun n => (result.output n).txIn

def Result.txStep (result : Result N p) :
    Temporal.Trace N mac_top_pack_unpack_pilot.spec.formal.TxStep :=
  fun n => (result.output n).txStep

def Result.ptxSlot (result : Result N p) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.PtxSlotUse :=
  fun n => (result.output n).ptxSlot

def Result.txBeat (result : Result N p) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.BeatCov :=
  fun n => (result.output n).txBeat

def Result.txEop (result : Result N p) (index0 : Fin 2) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.EopCov :=
  fun n => (result.output n).txEop index0

def Result.txFrame (result : Result N p) (index0 : Fin 2) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.TxFrameCov :=
  fun n => (result.output n).txFrame index0

def Result.txStart (result : Result N p) (index0 : Fin 2) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.TxStartCov :=
  fun n => (result.output n).txStart index0

def Result.ptxSkip (result : Result N p) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.PtxSkipCov :=
  fun n => (result.output n).ptxSkip

def Result.ptxAnswer (result : Result N p) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.PtxAnswerCov :=
  fun n => (result.output n).ptxAnswer

def Result.tx (result : Result N p) :
    Temporal.StateTrace N mac_top_pack_unpack_pilot.spec.formal.TxState :=
  Vera.TestBench.Result.stateTrace result ((designSpec.state .tx).init p)
    fun output => output.tx

def withProducedWires (wires : Wires N p) (result : Result N p) :
    Wires N p :=
  { wires with
    txIn := result.txIn
    txStep := result.txStep }

def withProducedEvents (events : Events N p) (result : Result N p) :
    Events N p :=
  { events with
    ptxSlot := result.ptxSlot
    txBeat := result.txBeat
    txEop := result.txEop
    txFrame := result.txFrame
    txStart := result.txStart
    ptxSkip := result.ptxSkip
    ptxAnswer := result.ptxAnswer }

def withProducedState (state : State N p) (result : Result N p) :
    State N p :=
  { state with tx := result.tx }

end mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.TxModel
