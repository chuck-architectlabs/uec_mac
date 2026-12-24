import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.DebugMonitor
import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.DebugMonitor
import Vera2.TestBench.Runtime.Facts

/-!
# Debug monitor certificate

On each operational stretch the monitor's state entering cycle k holds the
spec's `dbg` state before cycle k (the scan of `DbgState.step` over the
stretch). So each cycle's rows are the spec's debug wires, and the state
follows. The monitor owns no clause and reports nothing.
-/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.DebugMonitor

open Generated.Proof.DebugMonitor
open Generated.Impl.DebugMonitor
open User.Impl.DebugMonitor (ptxOf prxOf outputOf)

variable {N M : Nat} {p : Params}

private abbrev impl (p : Params) := User.Impl.DebugMonitor.implementation p

/-- The monitor's cycle inputs, as the generated runner builds them. -/
private def cycles (signals : Signals N p) (wires : Wires N p) :
    Temporal.Trace N (CycleInput p) :=
  fun n => {
      ptx_vld := signals.ptx_vld n
      ptx_port := signals.ptx_port n
      ptx_d := signals.ptx_d n
      ptx_c := signals.ptx_c n
      prx_vld := signals.prx_vld n
      prx_port := signals.prx_port n
      prx_d := signals.prx_d n
      prx_c := signals.prx_c n
      txc_vld := signals.txc_vld n
      txc_seg_vld := signals.txc_seg_vld n
      txc_sop := signals.txc_sop n
      txc_eop := signals.txc_eop n
      txc_eop_bytes := signals.txc_eop_bytes n
      txc_fcs_ctrl := signals.txc_fcs_ctrl n
      rxc_vld := signals.rxc_vld n
      rxc_seg_vld := signals.rxc_seg_vld n
      rxc_sop := signals.rxc_sop n
      rxc_eop := signals.rxc_eop n
      rxc_eop_bytes := signals.rxc_eop_bytes n
      rxStep := wires.rxStep n
      operationalActive := wires.operationalActive n
    }

private abbrev result (s : Signals N p) (w : Wires N p) :=
  Vera.TestBench.run (impl p) false w.operationalActive (cycles s w)

/-- The spec's `dbg` state on a stretch. -/
private def dbgT (X : Temporal.Trace M (CycleInput p)) : Temporal.StateTrace M DbgState :=
  Temporal.StateTrace.scan (DbgState.init p) (fun st i => st.step i.1 i.2)
    fun m => (ptxOf p (X m), prxOf p (X m))

private theorem inv_stateBefore (X : Temporal.Trace M (CycleInput p)) :
    ∀ k (hk : k ≤ M), ((impl p).stateBefore X k).dbg = dbgT X ⟨k, by omega⟩
  | 0, _ => rfl
  | k + 1, hk => by
    have ih := inv_stateBefore X k (by omega)
    rw [Vera.TestBench.Implementation.stateBefore_succ _ _ (show k < M by omega)]
    show (((impl p).stateBefore X k).dbg).step (ptxOf p (X ⟨k, _⟩)) (prxOf p (X ⟨k, _⟩)) = _
    rw [ih]
    exact (Temporal.StateTrace.scan_after (DbgState.init p) (fun st i => st.step i.1 i.2)
      (fun m => (ptxOf p (X m), prxOf p (X m))) (⟨k, by omega⟩ : Fin M)).symm

/-- Cycle `n`'s outputs are the rows of the `dbg` state before it. -/
private theorem output_eq (X : Temporal.Trace M (CycleInput p)) (n : Fin M) :
    ((impl p).step ((impl p).stateBefore X n) (X n)).output = outputOf p ((dbgT X).before n) (X n) := by
  show outputOf p ((impl p).stateBefore X n).dbg (X n) = _
  rw [inv_stateBefore X n.val (Nat.le_of_lt n.isLt)]
  rfl

/-- On a stretch, the monitor's outputs are its steps'. -/
private theorem output_on {s : Signals N p} {w : Wires N p} {epoch : Temporal.Epoch N}
    (he : epoch ∈ Temporal.Trace.epochs w.operationalActive) (n : Fin epoch.length) :
    (result s w).output (epoch.get n) =
      ((impl p).step ((impl p).stateBefore ((cycles s w).slice epoch) n)
        ((cycles s w).slice epoch n)).output :=
  Vera.TestBench.run_output_on_epoch _ _ _ he n

private theorem dbg_slice {s : Signals N p} {w : Wires N p} {epoch : Temporal.Epoch N}
    (he : epoch ∈ Temporal.Trace.epochs w.operationalActive) :
    (Result.dbg (result s w)).slice epoch = dbgT ((cycles s w).slice epoch) := by
  unfold Result.dbg
  rw [Vera.TestBench.stateTrace_run_on_epoch _ _ _ _ he]
  funext b
  refine Fin.cases rfl (fun i => ?_) b
  show (Vera.TestBench.Result.stateTrace _ _ _).after i = (dbgT _).after i
  rw [Vera.TestBench.Result.stateTrace_after, Vera.TestBench.run_active, if_pos rfl,
    Vera.TestBench.run_always_output, output_eq]
  exact (Temporal.StateTrace.scan_after (DbgState.init p) (fun st i => st.step i.1 i.2)
    (fun m => (ptxOf p ((cycles s w).slice epoch m), prxOf p ((cycles s w).slice epoch m))) i).symm

private theorem observe_main (s : Signals N p) (w : Wires N p) (e : Events N p)
    (st : State N p) :
    let r := result s w
    let w' := withProducedWires w r
    let st' := withProducedState st r
    designSpec.WireHolds .ptxCols s w' e st' ∧
      designSpec.WireHolds .prxCols s w' e st' ∧
      designSpec.WireHolds .ptxFrames s w' e st' ∧
      designSpec.WireHolds .prxFrames s w' e st' ∧
      designSpec.WireHolds .txcSegs s w' e st' ∧
      designSpec.WireHolds .rxcSegs s w' e st' ∧
      designSpec.WireHolds .rxcPair s w' e st' ∧
      designSpec.WireHolds .prxBucket s w' e st' ∧
      designSpec.StateHolds .dbg s w' e st' := by
  intro r w' st'
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · intro epoch he
    funext n
    show ((result s w).output (epoch.get n)).ptxCols = _
    rw [output_on (s := s) (w := w) he, output_eq]
    rfl
  · intro epoch he
    funext n
    show ((result s w).output (epoch.get n)).prxCols = _
    rw [output_on (s := s) (w := w) he, output_eq]
    rfl
  · intro epoch he
    funext n
    show ((result s w).output (epoch.get n)).ptxFrames =
      (framesStep (((Result.dbg (result s w)).slice epoch).before n).ptx _).2
    rw [output_on (s := s) (w := w) he, output_eq, dbg_slice (s := s) (w := w) he]
    rfl
  · intro epoch he
    funext n
    show ((result s w).output (epoch.get n)).prxFrames =
      (framesStep (((Result.dbg (result s w)).slice epoch).before n).prx _).2
    rw [output_on (s := s) (w := w) he, output_eq, dbg_slice (s := s) (w := w) he]
    rfl
  · intro epoch he
    funext n
    show ((result s w).output (epoch.get n)).txcSegs = _
    rw [output_on (s := s) (w := w) he, output_eq]
    rfl
  · intro epoch he
    funext n
    show ((result s w).output (epoch.get n)).rxcSegs = _
    rw [output_on (s := s) (w := w) he, output_eq]
    rfl
  · intro epoch he
    funext n
    show ((result s w).output (epoch.get n)).rxcPair = _
    rw [output_on (s := s) (w := w) he, output_eq]
    rfl
  · intro epoch he
    funext n
    show ((result s w).output (epoch.get n)).prxBucket = _
    rw [output_on (s := s) (w := w) he, output_eq]
    rfl
  · intro epoch he
    show (Result.dbg (result s w)).slice epoch = _
    rw [dbg_slice (s := s) (w := w) he]
    rfl

/-- The monitor never reports a cause. -/
private theorem no_errors (s : Signals N p) (w : Wires N p) (c : ErrorCause) :
    c ∉ (result s w).errors := by
  rw [Vera.TestBench.not_mem_run_errors (impl p) _ c rfl]
  intro epoch _
  simp [Vera.TestBench.Implementation.Reports, impl, User.Impl.DebugMonitor.implementation,
    User.Impl.DebugMonitor.step, User.Impl.DebugMonitor.finish]

theorem correctness (p : Params) :
    Correctness (User.Impl.DebugMonitor.implementation p) where
  observe signals wires events state := observe_main signals wires events state
  sound _ _ _ _ _ _ := trivial
  complete signals wires _ _ cause _ := no_errors signals wires cause

end mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.DebugMonitor
