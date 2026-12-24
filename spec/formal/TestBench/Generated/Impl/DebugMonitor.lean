import mac_top_pack_unpack_pilot.spec.formal.Spec.TestBenchSpec
import Vera2.TestBench.Runtime

/-! Generated shell for `Component.debugMonitor`. -/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.DebugMonitor

variable {N : Nat} {p : Params}

structure CycleInput (p : Params) where
  ptx_vld : Bool
  ptx_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  ptx_d : Vector (BitVec 64) p.OUT_N
  ptx_c : Vector (BitVec 8) p.OUT_N
  prx_vld : Bool
  prx_port : BitVec mac_top_pack_unpack_pilot.spec.formal.portW
  prx_d : Vector (BitVec 64) p.OUT_N
  prx_c : Vector (BitVec 8) p.OUT_N
  txc_vld : Bool
  txc_seg_vld : BitVec p.NUM_SEG
  txc_sop : BitVec p.NUM_SEG
  txc_eop : BitVec p.NUM_SEG
  txc_eop_bytes : Vector (BitVec p.EOP_BYTES_W) p.NUM_SEG
  txc_fcs_ctrl : Vector (BitVec 2) p.NUM_SEG
  rxc_vld : Bool
  rxc_seg_vld : BitVec p.NUM_SEG
  rxc_sop : BitVec p.NUM_SEG
  rxc_eop : BitVec p.NUM_SEG
  rxc_eop_bytes : Vector (BitVec p.EOP_BYTES_W) p.NUM_SEG
  rxStep : mac_top_pack_unpack_pilot.spec.formal.RxStep
  operationalActive : Bool

structure Produced (p : Params) where
  ptxCols : String
  prxCols : String
  ptxFrames : String
  prxFrames : String
  txcSegs : String
  rxcSegs : String
  rxcPair : String
  prxBucket : String
  dbg : mac_top_pack_unpack_pilot.spec.formal.DbgState

abbrev Implementation (p : Params) :=
  Vera.TestBench.Implementation (CycleInput p) (Produced p) ErrorCause

abbrev Result (N : Nat) (p : Params) :=
  Vera.TestBench.Result N (Produced p) ErrorCause

def run (implementation : Implementation p) {N : Nat}
    (active : Temporal.Trace N Bool)
    (ptx_vld : Temporal.Trace N Bool)
    (ptx_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (ptx_d : Temporal.Trace N (Vector (BitVec 64) p.OUT_N))
    (ptx_c : Temporal.Trace N (Vector (BitVec 8) p.OUT_N))
    (prx_vld : Temporal.Trace N Bool)
    (prx_port : Temporal.Trace N (BitVec mac_top_pack_unpack_pilot.spec.formal.portW))
    (prx_d : Temporal.Trace N (Vector (BitVec 64) p.OUT_N))
    (prx_c : Temporal.Trace N (Vector (BitVec 8) p.OUT_N))
    (txc_vld : Temporal.Trace N Bool)
    (txc_seg_vld : Temporal.Trace N (BitVec p.NUM_SEG))
    (txc_sop : Temporal.Trace N (BitVec p.NUM_SEG))
    (txc_eop : Temporal.Trace N (BitVec p.NUM_SEG))
    (txc_eop_bytes : Temporal.Trace N (Vector (BitVec p.EOP_BYTES_W) p.NUM_SEG))
    (txc_fcs_ctrl : Temporal.Trace N (Vector (BitVec 2) p.NUM_SEG))
    (rxc_vld : Temporal.Trace N Bool)
    (rxc_seg_vld : Temporal.Trace N (BitVec p.NUM_SEG))
    (rxc_sop : Temporal.Trace N (BitVec p.NUM_SEG))
    (rxc_eop : Temporal.Trace N (BitVec p.NUM_SEG))
    (rxc_eop_bytes : Temporal.Trace N (Vector (BitVec p.EOP_BYTES_W) p.NUM_SEG))
    (rxStep : Temporal.Trace N mac_top_pack_unpack_pilot.spec.formal.RxStep)
    (operationalActive : Temporal.Trace N Bool) :
    Result N p :=
  Vera.TestBench.run implementation false active fun n =>
    {
      ptx_vld := ptx_vld n
      ptx_port := ptx_port n
      ptx_d := ptx_d n
      ptx_c := ptx_c n
      prx_vld := prx_vld n
      prx_port := prx_port n
      prx_d := prx_d n
      prx_c := prx_c n
      txc_vld := txc_vld n
      txc_seg_vld := txc_seg_vld n
      txc_sop := txc_sop n
      txc_eop := txc_eop n
      txc_eop_bytes := txc_eop_bytes n
      txc_fcs_ctrl := txc_fcs_ctrl n
      rxc_vld := rxc_vld n
      rxc_seg_vld := rxc_seg_vld n
      rxc_sop := rxc_sop n
      rxc_eop := rxc_eop n
      rxc_eop_bytes := rxc_eop_bytes n
      rxStep := rxStep n
      operationalActive := operationalActive n
    }

def Result.ptxCols (result : Result N p) :
    Temporal.Trace N String :=
  fun n => (result.output n).ptxCols

def Result.prxCols (result : Result N p) :
    Temporal.Trace N String :=
  fun n => (result.output n).prxCols

def Result.ptxFrames (result : Result N p) :
    Temporal.Trace N String :=
  fun n => (result.output n).ptxFrames

def Result.prxFrames (result : Result N p) :
    Temporal.Trace N String :=
  fun n => (result.output n).prxFrames

def Result.txcSegs (result : Result N p) :
    Temporal.Trace N String :=
  fun n => (result.output n).txcSegs

def Result.rxcSegs (result : Result N p) :
    Temporal.Trace N String :=
  fun n => (result.output n).rxcSegs

def Result.rxcPair (result : Result N p) :
    Temporal.Trace N String :=
  fun n => (result.output n).rxcPair

def Result.prxBucket (result : Result N p) :
    Temporal.Trace N String :=
  fun n => (result.output n).prxBucket

def Result.dbg (result : Result N p) :
    Temporal.StateTrace N mac_top_pack_unpack_pilot.spec.formal.DbgState :=
  Vera.TestBench.Result.stateTrace result ((designSpec.state .dbg).init p)
    fun output => output.dbg

def withProducedWires (wires : Wires N p) (result : Result N p) :
    Wires N p :=
  { wires with
    ptxCols := result.ptxCols
    prxCols := result.prxCols
    ptxFrames := result.ptxFrames
    prxFrames := result.prxFrames
    txcSegs := result.txcSegs
    rxcSegs := result.rxcSegs
    rxcPair := result.rxcPair
    prxBucket := result.prxBucket }

def withProducedState (state : State N p) (result : Result N p) :
    State N p :=
  { state with dbg := result.dbg }

end mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.DebugMonitor
