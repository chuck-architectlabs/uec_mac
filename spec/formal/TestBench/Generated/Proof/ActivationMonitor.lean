import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.ActivationMonitor

/-! Generated correctness obligations for `Component.activationMonitor`. -/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.ActivationMonitor

open Generated.Impl.ActivationMonitor

variable {N : Nat} {p : Params}

def ClausesForCauseHold (cause : ErrorCause) (p : Params)
    (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p) : Prop :=
  match cause with
  | .parameters =>
      designSpec.HoldsInDomain .global
        (fun signals wires events state =>
          ((designSpec.clauses .global).predicate Global.Clause.paramsWellFormed
            p signals wires events state))
        signals wires events state
  | .resetSplit =>
      designSpec.HoldsInDomain .global
        (fun signals wires events state =>
          ((designSpec.clauses .global).predicate Global.Clause.resetsTogether
            p signals wires events state))
        signals wires events state
  | _ => True

def CorrectlyComputed (implementation : Implementation p) : Prop :=
  ∀ {N : Nat} (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p),
    let result := run implementation (N := N) (fun _ => true)
      signals.rst_txc_n signals.rst_core_n
    let wires := withProducedWires wires result
    designSpec.WireHolds .operationalActive signals wires events state ∧
      designSpec.WireHolds .resetActive signals wires events state

def Sound (implementation : Implementation p) : Prop :=
  ∀ {N : Nat} (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p) (cause : ErrorCause),
    let result := run implementation (N := N) (fun _ => true)
      signals.rst_txc_n signals.rst_core_n
    cause ∉ result.errors →
      ClausesForCauseHold cause p signals
        (withProducedWires wires result) events state

def Complete (implementation : Implementation p) : Prop :=
  ∀ {N : Nat} (signals : Signals N p) (wires : Wires N p)
    (events : Events N p) (state : State N p) (cause : ErrorCause),
    let result := run implementation (N := N) (fun _ => true)
      signals.rst_txc_n signals.rst_core_n
    ClausesForCauseHold cause p signals
      (withProducedWires wires result) events state →
      cause ∉ result.errors

structure Correctness (implementation : Implementation p) : Prop where
  observe : CorrectlyComputed implementation
  sound : Sound implementation
  complete : Complete implementation

end mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.ActivationMonitor
