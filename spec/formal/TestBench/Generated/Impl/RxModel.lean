import mac_top_pack_unpack_pilot.spec.formal.Spec.TestBenchSpec
import Vera2.TestBench.Runtime

/-! Generated shell for `Component.rxModel`. -/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.RxModel

variable {N : Nat} {p : Params}

structure CycleInput (p : Params) where
  prx_vld : Bool
  prx_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  prx_d : Vector (BitVec 64) p.OUT_N
  prx_c : Vector (BitVec 8) p.OUT_N
  rxc_vld : Bool
  rxc_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  rxc_seg_vld : BitVec p.NUM_SEG
  rxc_sop : BitVec p.NUM_SEG
  rxc_eop : BitVec p.NUM_SEG
  rxc_eop_bytes : Vector (BitVec p.EOP_BYTES_W) p.NUM_SEG
  rxc_data : Vector (BitVec 64) p.IN_W
  rxc_eop_err : BitVec p.NUM_SEG
  rxc_err_cause : Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.causeW) p.NUM_SEG
  stat_rx_vld : BitVec mac_top_pack_unpack_pilot.spec.formal.statRxLanes
  stat_rx_port :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.statRxLanes
  stat_rx_drop : BitVec mac_top_pack_unpack_pilot.spec.formal.statRxLanes
  stat_rx_len :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.lenW) mac_top_pack_unpack_pilot.spec.formal.statRxLanes
  stat_rx_mc : BitVec mac_top_pack_unpack_pilot.spec.formal.statRxLanes
  stat_rx_bc : BitVec mac_top_pack_unpack_pilot.spec.formal.statRxLanes
  stat_rx_ctl : BitVec mac_top_pack_unpack_pilot.spec.formal.statRxLanes
  stat_rx_cause :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.causeW) mac_top_pack_unpack_pilot.spec.formal.statRxLanes
  stat_rx_oor : BitVec mac_top_pack_unpack_pilot.spec.formal.statRxLanes
  stat_rxd_vld : Bool
  stat_rxd_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  stat_rxd_n_runt : BitVec mac_top_pack_unpack_pilot.spec.formal.rxdCountW
  stat_rxd_n_dis : BitVec mac_top_pack_unpack_pilot.spec.formal.rxdCountW
  stat_rxd_n_lost : BitVec mac_top_pack_unpack_pilot.spec.formal.rxdCountW
  err_rx_vld : BitVec mac_top_pack_unpack_pilot.spec.formal.errRxLanes
  err_rx_port :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.errRxLanes
  err_rx_code :
    Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.errRxW) mac_top_pack_unpack_pilot.spec.formal.errRxLanes
  err_core_vld : Bool
  err_core_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  err_core_code : BitVec mac_top_pack_unpack_pilot.spec.formal.errRxW
  cfg : List mac_top_pack_unpack_pilot.spec.formal.PortCfg
  operationalActive : Bool

structure Produced (p : Params) where
  rxIn : mac_top_pack_unpack_pilot.spec.formal.RxIn
  rxStep : mac_top_pack_unpack_pilot.spec.formal.RxStep
  rxcSlot : Option mac_top_pack_unpack_pilot.spec.formal.RxcSlotDelay
  rxEnd : (index0 : Fin 4) → Option mac_top_pack_unpack_pilot.spec.formal.RxEndCov
  prxCycle : Option mac_top_pack_unpack_pilot.spec.formal.PrxCycleCov
  rxcBeat : Option mac_top_pack_unpack_pilot.spec.formal.BeatCov
  rxcEop : (index0 : Fin 2) → Option mac_top_pack_unpack_pilot.spec.formal.EopCov
  rxSopLatency : (index0 : Fin 2) → Option mac_top_pack_unpack_pilot.spec.formal.LatencyCov
  rx : mac_top_pack_unpack_pilot.spec.formal.RxState

abbrev Implementation (p : Params) :=
  Vera.TestBench.Implementation (CycleInput p) (Produced p) ErrorCause

abbrev Result (N : Nat) (p : Params) :=
  Vera.TestBench.Result N (Produced p) ErrorCause

def run (implementation : Implementation p) {N : Nat}
    (active : Temporal.Trace N Bool)
    (prx_vld : Temporal.Trace N Bool)
    (prx_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (prx_d : Temporal.Trace N (Vector (BitVec 64) p.OUT_N))
    (prx_c : Temporal.Trace N (Vector (BitVec 8) p.OUT_N))
    (rxc_vld : Temporal.Trace N Bool)
    (rxc_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (rxc_seg_vld : Temporal.Trace N (BitVec p.NUM_SEG))
    (rxc_sop : Temporal.Trace N (BitVec p.NUM_SEG))
    (rxc_eop : Temporal.Trace N (BitVec p.NUM_SEG))
    (rxc_eop_bytes : Temporal.Trace N (Vector (BitVec p.EOP_BYTES_W) p.NUM_SEG))
    (rxc_data : Temporal.Trace N (Vector (BitVec 64) p.IN_W))
    (rxc_eop_err : Temporal.Trace N (BitVec p.NUM_SEG))
    (rxc_err_cause :
      Temporal.Trace N (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.causeW) p.NUM_SEG))
    (stat_rx_vld : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statRxLanes))
    (stat_rx_port :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.statRxLanes))
    (stat_rx_drop : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statRxLanes))
    (stat_rx_len :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.lenW) mac_top_pack_unpack_pilot.spec.formal.statRxLanes))
    (stat_rx_mc : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statRxLanes))
    (stat_rx_bc : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statRxLanes))
    (stat_rx_ctl : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statRxLanes))
    (stat_rx_cause :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.causeW) mac_top_pack_unpack_pilot.spec.formal.statRxLanes))
    (stat_rx_oor : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.statRxLanes))
    (stat_rxd_vld : Temporal.Trace N Bool)
    (stat_rxd_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (stat_rxd_n_runt : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.rxdCountW))
    (stat_rxd_n_dis : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.rxdCountW))
    (stat_rxd_n_lost : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.rxdCountW))
    (err_rx_vld : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.errRxLanes))
    (err_rx_port :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.portW) mac_top_pack_unpack_pilot.spec.formal.errRxLanes))
    (err_rx_code :
      Temporal.Trace N   (Vector (BitVec mac_top_pack_unpack_pilot.spec.formal.errRxW) mac_top_pack_unpack_pilot.spec.formal.errRxLanes))
    (err_core_vld : Temporal.Trace N Bool)
    (err_core_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (err_core_code : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.errRxW))
    (cfg : Temporal.Trace N (List mac_top_pack_unpack_pilot.spec.formal.PortCfg))
    (operationalActive : Temporal.Trace N Bool) :
    Result N p :=
  Vera.TestBench.run implementation false active fun n =>
    {
      prx_vld := prx_vld n
      prx_port := prx_port n
      prx_d := prx_d n
      prx_c := prx_c n
      rxc_vld := rxc_vld n
      rxc_port := rxc_port n
      rxc_seg_vld := rxc_seg_vld n
      rxc_sop := rxc_sop n
      rxc_eop := rxc_eop n
      rxc_eop_bytes := rxc_eop_bytes n
      rxc_data := rxc_data n
      rxc_eop_err := rxc_eop_err n
      rxc_err_cause := rxc_err_cause n
      stat_rx_vld := stat_rx_vld n
      stat_rx_port := stat_rx_port n
      stat_rx_drop := stat_rx_drop n
      stat_rx_len := stat_rx_len n
      stat_rx_mc := stat_rx_mc n
      stat_rx_bc := stat_rx_bc n
      stat_rx_ctl := stat_rx_ctl n
      stat_rx_cause := stat_rx_cause n
      stat_rx_oor := stat_rx_oor n
      stat_rxd_vld := stat_rxd_vld n
      stat_rxd_port := stat_rxd_port n
      stat_rxd_n_runt := stat_rxd_n_runt n
      stat_rxd_n_dis := stat_rxd_n_dis n
      stat_rxd_n_lost := stat_rxd_n_lost n
      err_rx_vld := err_rx_vld n
      err_rx_port := err_rx_port n
      err_rx_code := err_rx_code n
      err_core_vld := err_core_vld n
      err_core_port := err_core_port n
      err_core_code := err_core_code n
      cfg := cfg n
      operationalActive := operationalActive n
    }

def Result.rxIn (result : Result N p) :
    Temporal.Trace N mac_top_pack_unpack_pilot.spec.formal.RxIn :=
  fun n => (result.output n).rxIn

def Result.rxStep (result : Result N p) :
    Temporal.Trace N mac_top_pack_unpack_pilot.spec.formal.RxStep :=
  fun n => (result.output n).rxStep

def Result.rxcSlot (result : Result N p) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.RxcSlotDelay :=
  fun n => (result.output n).rxcSlot

def Result.rxEnd (result : Result N p) (index0 : Fin 4) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.RxEndCov :=
  fun n => (result.output n).rxEnd index0

def Result.prxCycle (result : Result N p) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.PrxCycleCov :=
  fun n => (result.output n).prxCycle

def Result.rxcBeat (result : Result N p) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.BeatCov :=
  fun n => (result.output n).rxcBeat

def Result.rxcEop (result : Result N p) (index0 : Fin 2) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.EopCov :=
  fun n => (result.output n).rxcEop index0

def Result.rxSopLatency (result : Result N p) (index0 : Fin 2) :
    Temporal.EventTrace N mac_top_pack_unpack_pilot.spec.formal.LatencyCov :=
  fun n => (result.output n).rxSopLatency index0

def Result.rx (result : Result N p) :
    Temporal.StateTrace N mac_top_pack_unpack_pilot.spec.formal.RxState :=
  Vera.TestBench.Result.stateTrace result ((designSpec.state .rx).init p)
    fun output => output.rx

def withProducedWires (wires : Wires N p) (result : Result N p) :
    Wires N p :=
  { wires with
    rxIn := result.rxIn
    rxStep := result.rxStep }

def withProducedEvents (events : Events N p) (result : Result N p) :
    Events N p :=
  { events with
    rxcSlot := result.rxcSlot
    rxEnd := result.rxEnd
    prxCycle := result.prxCycle
    rxcBeat := result.rxcBeat
    rxcEop := result.rxcEop
    rxSopLatency := result.rxSopLatency }

def withProducedState (state : State N p) (result : Result N p) :
    State N p :=
  { state with rx := result.rx }

end mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.RxModel
