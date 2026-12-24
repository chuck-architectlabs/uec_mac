import mac_top_pack_unpack_pilot.spec.formal.Spec.TestBenchSpec
import Vera2.TestBench.Runtime

/-! Generated shell for `Component.activationMonitor`. -/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.ActivationMonitor

variable {N : Nat} {p : Params}

structure CycleInput (p : Params) where
  rst_txc_n : Bool
  rst_core_n : Bool

structure Produced (p : Params) where
  operationalActive : Bool
  resetActive : Bool

abbrev Implementation (p : Params) :=
  Vera.TestBench.Implementation (CycleInput p) (Produced p) ErrorCause

abbrev Result (N : Nat) (p : Params) :=
  Vera.TestBench.Result N (Produced p) ErrorCause

def run (implementation : Implementation p) {N : Nat}
    (active : Temporal.Trace N Bool)
    (rst_txc_n : Temporal.Trace N Bool)
    (rst_core_n : Temporal.Trace N Bool) :
    Result N p :=
  Vera.TestBench.run implementation true active fun n =>
    { rst_txc_n := rst_txc_n n, rst_core_n := rst_core_n n }

def Result.operationalActive (result : Result N p) :
    Temporal.Trace N Bool :=
  fun n => (result.output n).operationalActive

def Result.resetActive (result : Result N p) :
    Temporal.Trace N Bool :=
  fun n => (result.output n).resetActive

def withProducedWires (wires : Wires N p) (result : Result N p) :
    Wires N p :=
  { wires with
    operationalActive := result.operationalActive
    resetActive := result.resetActive }

end mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.ActivationMonitor
