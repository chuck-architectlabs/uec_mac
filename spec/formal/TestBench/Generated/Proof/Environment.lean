import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.Environment

/-! Generated correctness obligations for the assembled testbench. -/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.Environment

open Generated.Impl.Environment

def CorrectlyComputed (p : Params) : Prop :=
  ∀ {N : Nat} (signals : Signals N p),
    let result := run p signals
    (∀ field, designSpec.WireHolds field signals result.wires
      result.events result.state) ∧
    (∀ field, designSpec.EventHolds field signals result.wires
      result.events result.state) ∧
      ∀ field, designSpec.StateHolds field signals result.wires
        result.events result.state

def Sound (p : Params) : Prop :=
  ∀ {N : Nat} (signals : Signals N p),
    let result := run p signals
    result.Passes → designSpec.Denotes signals

def Complete (p : Params) : Prop :=
  ∀ {N : Nat} (signals : Signals N p),
    let result := run p signals
    designSpec.Denotes signals → result.Passes

structure Correctness (p : Params) : Prop where
  observe : CorrectlyComputed p
  sound : Sound p
  complete : Complete p

end mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.Environment
