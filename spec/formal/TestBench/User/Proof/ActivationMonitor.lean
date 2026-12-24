import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.ActivationMonitor
import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.ActivationMonitor
import Vera2.TestBench.Runtime.Facts

/-!
# Activation monitor certificate

The monitor runs on every cycle, outputs the spec's two activation wires of
the cycle's resets, reports `resetSplit` on exactly the cycles whose resets
differ (`resetsTogether`, spec <a3>), and reports `parameters` from `finish`
exactly when the build is not legal.
-/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.ActivationMonitor

open Generated.Proof.ActivationMonitor
open Generated.Impl.ActivationMonitor

variable {N : Nat} {p : Params}

private abbrev impl (p : Params) := User.Impl.ActivationMonitor.implementation p

private abbrev cycles (signals : Signals N p) : Temporal.Trace N (CycleInput p) :=
  fun n => { rst_txc_n := signals.rst_txc_n n, rst_core_n := signals.rst_core_n n }

private theorem output_eq (signals : Signals N p) (n : Fin N) :
    (run (impl p) (fun _ => true) signals.rst_txc_n signals.rst_core_n).output n =
      { operationalActive := signals.rst_txc_n n && signals.rst_core_n n
        resetActive := !(signals.rst_txc_n n && signals.rst_core_n n) } := by
  change (Vera.TestBench.run (impl p) true (fun _ => true) (cycles signals)).output n = _
  rw [Vera.TestBench.run_always_output]
  rfl

/-- The run reports a cause exactly when a step does (`resetSplit` on a cycle
whose resets differ) or `finish` does (`parameters`). -/
private theorem mem_errors (signals : Signals N p) (cause : ErrorCause) :
    cause ∈ (run (impl p) (fun _ => true) signals.rst_txc_n signals.rst_core_n).errors ↔
      (∃ n : Fin N, cause ∈ User.Impl.ActivationMonitor.stepErrors (cycles signals n)) ∨
        cause ∈ User.Impl.ActivationMonitor.finishErrors p := by
  change cause ∈ (Vera.TestBench.run (impl p) true (fun _ => true) (cycles signals)).errors ↔ _
  rw [Vera.TestBench.mem_run_always_errors, Vera.TestBench.Implementation.Reports]
  rfl

private theorem params_iff (signals : Signals N p) (wires : Wires N p) (events : Events N p)
    (state : State N p) :
    ClausesForCauseHold .parameters p signals wires events state ↔ ParamsWellFormed p :=
  Iff.rfl

private theorem resets_iff (signals : Signals N p) (wires : Wires N p) (events : Events N p)
    (state : State N p) :
    ClausesForCauseHold .resetSplit p signals wires events state ↔
      ∀ n, signals.rst_txc_n n = signals.rst_core_n n :=
  Iff.rfl

private theorem resetSplit_mem_step (x : CycleInput p) :
    ErrorCause.resetSplit ∈ User.Impl.ActivationMonitor.stepErrors x ↔ x.rst_txc_n ≠ x.rst_core_n := by
  unfold User.Impl.ActivationMonitor.stepErrors User.Impl.ActivationMonitor.resetsOk
  by_cases h : x.rst_txc_n = x.rst_core_n <;> simp [h]

private theorem resetSplit_not_finish :
    ErrorCause.resetSplit ∉ User.Impl.ActivationMonitor.finishErrors p := by
  unfold User.Impl.ActivationMonitor.finishErrors
  split <;> simp

private theorem parameters_not_step (x : CycleInput p) :
    ErrorCause.parameters ∉ User.Impl.ActivationMonitor.stepErrors x := by
  unfold User.Impl.ActivationMonitor.stepErrors
  split <;> simp

theorem correctness (p : Params) :
    Correctness (User.Impl.ActivationMonitor.implementation p) where
  observe signals wires events state := by
    refine ⟨?_, ?_⟩
    · show (fun n => (run (impl p) (fun _ => true) signals.rst_txc_n
          signals.rst_core_n).output n |>.operationalActive) = _
      funext n
      rw [output_eq]
      rfl
    · show (fun n => (run (impl p) (fun _ => true) signals.rst_txc_n
          signals.rst_core_n).output n |>.resetActive) = _
      funext n
      rw [output_eq]
      rfl
  sound signals wires events state cause hno := by
    cases cause
    case parameters =>
      rw [params_iff]
      rw [mem_errors] at hno
      by_cases h : ParamsWellFormed p
      · exact h
      · exact absurd (Or.inr (by simp [User.Impl.ActivationMonitor.finishErrors,
          User.Impl.ActivationMonitor.paramsOk, h])) hno
    case resetSplit =>
      rw [resets_iff]
      rw [mem_errors] at hno
      intro n
      by_cases h : signals.rst_txc_n n = signals.rst_core_n n
      · exact h
      · exact absurd (Or.inl ⟨n, (resetSplit_mem_step (cycles signals n)).mpr h⟩) hno
    all_goals trivial
  complete signals wires events state cause hholds := by
    rw [mem_errors]
    cases cause
    case parameters =>
      rw [params_iff] at hholds
      rintro (⟨n, hn⟩ | h)
      · exact parameters_not_step _ hn
      · simp [User.Impl.ActivationMonitor.finishErrors, User.Impl.ActivationMonitor.paramsOk,
          hholds] at h
    case resetSplit =>
      rw [resets_iff] at hholds
      rintro (⟨n, hn⟩ | h)
      · exact ((resetSplit_mem_step (cycles signals n)).mp hn) (hholds n)
      · exact resetSplit_not_finish h
    all_goals
      rintro (⟨n, hn⟩ | h)
      · simp [User.Impl.ActivationMonitor.stepErrors] at hn
      · simp [User.Impl.ActivationMonitor.finishErrors] at h

end mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.ActivationMonitor
