import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.RxModel
import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.RxModel
import Vera2.TestBench.Runtime.Facts

/-!
# RX model certificate

On each operational stretch the model's state entering cycle k holds the
spec's `rx` state before cycle k (the scan of `rxStep` over the stretch) and
the cycle index k (`Inv`). So each cycle's `rxIn` and `rxStep` outputs are the
spec's wires, the events and the state follow, and the per-cycle verdicts
`stepOk` (`statRxBound` on the state after the cycle) and the end verdicts
`finalOk` are the clauses' predicates.
-/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.RxModel

open Generated.Proof.RxModel
open Generated.Impl.RxModel
open User.Impl.RxModel (rxInOf stepOk stepCauses stepErrors finalOk finalCauses finalErrors)

variable {N M : Nat} {p : Params}

/- The proofs never compute a step: keep `rxStep` folded, so unifying two of
its applications compares their arguments only. -/
attribute [local irreducible] rxStep

private abbrev impl (p : Params) := User.Impl.RxModel.implementation p

/-- The model's cycle inputs, as the generated runner builds them. -/
private def cycles (signals : Signals N p) (wires : Wires N p) :
    Temporal.Trace N (CycleInput p) :=
  fun n => {
      prx_vld := signals.prx_vld n
      prx_port := signals.prx_port n
      prx_d := signals.prx_d n
      prx_c := signals.prx_c n
      rxc_vld := signals.rxc_vld n
      rxc_port := signals.rxc_port n
      rxc_seg_vld := signals.rxc_seg_vld n
      rxc_sop := signals.rxc_sop n
      rxc_eop := signals.rxc_eop n
      rxc_eop_bytes := signals.rxc_eop_bytes n
      rxc_data := signals.rxc_data n
      rxc_eop_err := signals.rxc_eop_err n
      rxc_err_cause := signals.rxc_err_cause n
      stat_rx_vld := signals.stat_rx_vld n
      stat_rx_port := signals.stat_rx_port n
      stat_rx_drop := signals.stat_rx_drop n
      stat_rx_len := signals.stat_rx_len n
      stat_rx_mc := signals.stat_rx_mc n
      stat_rx_bc := signals.stat_rx_bc n
      stat_rx_ctl := signals.stat_rx_ctl n
      stat_rx_cause := signals.stat_rx_cause n
      stat_rx_oor := signals.stat_rx_oor n
      stat_rxd_vld := signals.stat_rxd_vld n
      stat_rxd_port := signals.stat_rxd_port n
      stat_rxd_n_runt := signals.stat_rxd_n_runt n
      stat_rxd_n_dis := signals.stat_rxd_n_dis n
      stat_rxd_n_lost := signals.stat_rxd_n_lost n
      err_rx_vld := signals.err_rx_vld n
      err_rx_port := signals.err_rx_port n
      err_rx_code := signals.err_rx_code n
      err_core_vld := signals.err_core_vld n
      err_core_port := signals.err_core_port n
      err_core_code := signals.err_core_code n
      cfg := wires.cfg n
      operationalActive := wires.operationalActive n
    }

private abbrev result (s : Signals N p) (w : Wires N p) :=
  Vera.TestBench.run (impl p) false w.operationalActive (cycles s w)

/-! ## The spec's model on one stretch -/

/-- The `rxIn` wire of a stretch. -/
private def rxInT (X : Temporal.Trace M (CycleInput p)) : Temporal.Trace M RxIn :=
  fun m => rxInOf p (X m) m.val

/-- The spec's `rx` state on a stretch. -/
private def rxT (X : Temporal.Trace M (CycleInput p)) : Temporal.StateTrace M RxState :=
  Temporal.StateTrace.scan (RxState.init p) (fun st i => (rxStep p i.1 st i.2).next)
    fun m => ((X m).cfg, rxInT X m)

/-- The `rxStep` wire of a stretch. -/
private def stepT (X : Temporal.Trace M (CycleInput p)) : Temporal.Trace M RxStep :=
  fun m => rxStep p (X m).cfg ((rxT X).before m) (rxInT X m)

/-- The state entering cycle `k` of a stretch. -/
private structure Inv (X : Temporal.Trace M (CycleInput p)) (k : Nat) (hk : k ≤ M)
    (st : User.Impl.RxModel.State p) : Prop where
  rx : st.rx = rxT X ⟨k, by omega⟩
  cycle : st.cycle = k

private theorem inv_stateBefore (X : Temporal.Trace M (CycleInput p)) :
    ∀ k (hk : k ≤ M), Inv X k hk ((impl p).stateBefore X k)
  | 0, _ => ⟨rfl, rfl⟩
  | k + 1, hk => by
    have ih := inv_stateBefore X k (by omega)
    rw [Vera.TestBench.Implementation.stateBefore_succ _ _ (show k < M by omega)]
    exact
      { rx := by
          show (rxStep p (X ⟨k, _⟩).cfg ((impl p).stateBefore X k).rx
            (rxInOf p (X ⟨k, _⟩) ((impl p).stateBefore X k).cycle)).next = _
          rw [ih.rx, ih.cycle]
          exact (Temporal.StateTrace.scan_after (RxState.init p)
            (fun st i => (rxStep p i.1 st i.2).next)
            (fun m => ((X m).cfg, rxInT X m)) (⟨k, by omega⟩ : Fin M)).symm
        cycle := by
          show ((impl p).stateBefore X k).cycle + 1 = k + 1
          rw [ih.cycle] }

private theorem inv_at (X : Temporal.Trace M (CycleInput p)) (n : Fin M) :
    Inv X n.val (Nat.le_of_lt n.isLt) ((impl p).stateBefore X n) :=
  inv_stateBefore X n.val (Nat.le_of_lt n.isLt)

/-- Cycle `n`'s step of the model is the spec's: its `rxIn`, its `rxStep`. -/
private theorem step_eq (X : Temporal.Trace M (CycleInput p)) (n : Fin M) :
    rxInOf p (X n) ((impl p).stateBefore X n).cycle = rxInT X n ∧
      rxStep p (X n).cfg ((impl p).stateBefore X n).rx
        (rxInOf p (X n) ((impl p).stateBefore X n).cycle) = stepT X n := by
  have hinv := inv_at X n
  rw [hinv.cycle, hinv.rx]
  exact ⟨rfl, rfl⟩

/-- The `rx` state after cycle `n` of a stretch is its step's. -/
private theorem rx_after (X : Temporal.Trace M (CycleInput p)) (n : Fin M) :
    (rxT X).after n = (stepT X n).next :=
  Temporal.StateTrace.scan_after (RxState.init p)
    (fun (st : RxState) (i : List PortCfg × RxIn) => (rxStep p i.1 st i.2).next)
    (fun m => ((X m).cfg, rxInT X m)) n

/-! ## Verdicts -/

/-- Each per-cycle clause at one cycle, from the cycle's `rxStep` (every
per-cycle RX clause reads only the `rxStep` wire). -/
private def clauseStep (c : ErrorCause) (r : RxStep) (_after : RxState) : Bool :=
  stepOk r c

private theorem stepOk_eq (X : Temporal.Trace M (CycleInput p)) (n : Fin M) (c : ErrorCause) :
    stepOk (stepT X n) c = clauseStep c (stepT X n) ((rxT X).after n) := rfl

private theorem mem_step_errors (X : Temporal.Trace M (CycleInput p)) (n : Fin M)
    (c : ErrorCause) :
    c ∈ ((impl p).step ((impl p).stateBefore X n) (X n)).errors ↔
      clauseStep c (stepT X n) ((rxT X).after n) = false := by
  change c ∈ stepErrors (rxStep p (X n).cfg ((impl p).stateBefore X n).rx
      (rxInOf p (X n) ((impl p).stateBefore X n).cycle)) ↔ _
  rw [(step_eq X n).2, ← stepOk_eq]
  unfold stepErrors
  rw [List.mem_filter, Bool.not_eq_true']
  refine ⟨And.right, fun h => ⟨?_, h⟩⟩
  cases c <;> first | (simp [stepCauses]; done) | exact Bool.noConfusion h

private theorem mem_finish_errors (st : (impl p).State) (c : ErrorCause) :
    c ∈ ((impl p).finish st).errors ↔ finalOk (User.Impl.RxModel.State.rx st) c = false := by
  change c ∈ finalErrors (User.Impl.RxModel.State.rx st) ↔ _
  unfold finalErrors
  rw [List.mem_filter, Bool.not_eq_true']
  refine ⟨And.right, fun h => ⟨?_, h⟩⟩
  cases c <;> first | (simp [finalCauses]; done) | exact Bool.noConfusion h

/-- One stretch avoids a cause exactly when its per-cycle clause holds on
every cycle and, if the stretch ends the observation, its end clause holds on
the final state. -/
private theorem not_reportsEnding_iff (X : Temporal.Trace M (CycleInput p)) (b : Bool)
    (c : ErrorCause) :
    ¬(impl p).ReportsEnding X b c ↔
      (∀ n, clauseStep c (stepT X n) ((rxT X).after n) = true) ∧
        (b = true → finalOk (rxT X).final c = true) := by
  unfold Vera.TestBench.Implementation.ReportsEnding
  rw [not_or, not_exists]
  apply and_congr
  · exact forall_congr' fun n => by rw [mem_step_errors]; simp
  · cases b
    · simp [impl, User.Impl.RxModel.implementation, User.Impl.RxModel.cancel]
    · simp only [if_true, mem_finish_errors, (inv_stateBefore X M (Nat.le_refl M)).rx]
      simp
      rfl

/-- Each cause's clauses, on each stretch: per cycle and at the end. -/
private theorem clauses_iff (s : Signals N p) (w : Wires N p) (e : Events N p)
    (st : State N p) (c : ErrorCause) :
    ClausesForCauseHold c p s w e st ↔
      ∀ epoch ∈ Temporal.Trace.epochs w.operationalActive,
        (∀ n, clauseStep c (w.rxStep.slice epoch n) ((st.rx.slice epoch).after n) = true) ∧
          (decide (epoch.start + epoch.length = N) = true →
            finalOk (st.rx.slice epoch).final c = true) := by
  cases c
  case rxIncomplete | statRxIncomplete | errRxIncomplete =>
    exact forall₂_congr fun _ _ => (and_iff_right fun _ => rfl).symm
  case prxGap | prxRate | rxEnableChange | rxcBeat | rxcPort | rxcCalendar | rxcLate | rxPacket
      | statRxEvent | statRxMismatch | errRxEvent | errRxMismatch =>
    exact forall₂_congr fun _ _ => (and_iff_left fun _ => rfl).symm
  all_goals exact ⟨fun _ _ _ => ⟨fun _ => rfl, fun _ => rfl⟩, fun _ => trivial⟩

/-! ## Stretches -/

/-- On a stretch, the model's outputs are its steps'. -/
private theorem output_on {s : Signals N p} {w : Wires N p} {epoch : Temporal.Epoch N}
    (he : epoch ∈ Temporal.Trace.epochs w.operationalActive) (n : Fin epoch.length) :
    (result s w).output (epoch.get n) =
      ((impl p).step ((impl p).stateBefore ((cycles s w).slice epoch) n)
        ((cycles s w).slice epoch n)).output :=
  Vera.TestBench.run_output_on_epoch _ _ _ he n

private theorem rxIn_slice {s : Signals N p} {w : Wires N p} {epoch : Temporal.Epoch N}
    (he : epoch ∈ Temporal.Trace.epochs w.operationalActive) :
    (Result.rxIn (result s w)).slice epoch = rxInT ((cycles s w).slice epoch) := by
  funext n
  show ((result s w).output (epoch.get n)).rxIn = _
  rw [output_on he]
  exact (step_eq _ n).1

private theorem rxStep_slice {s : Signals N p} {w : Wires N p} {epoch : Temporal.Epoch N}
    (he : epoch ∈ Temporal.Trace.epochs w.operationalActive) :
    (Result.rxStep (result s w)).slice epoch = stepT ((cycles s w).slice epoch) := by
  funext n
  show ((result s w).output (epoch.get n)).rxStep = _
  rw [output_on he]
  exact (step_eq _ n).2

private theorem rx_slice {s : Signals N p} {w : Wires N p} {epoch : Temporal.Epoch N}
    (he : epoch ∈ Temporal.Trace.epochs w.operationalActive) :
    (Result.rx (result s w)).slice epoch = rxT ((cycles s w).slice epoch) := by
  unfold Result.rx
  rw [Vera.TestBench.stateTrace_run_on_epoch _ _ _ _ he]
  funext b
  refine Fin.cases rfl (fun i => ?_) b
  show (Vera.TestBench.Result.stateTrace _ _ _).after i = (rxT _).after i
  rw [Vera.TestBench.Result.stateTrace_after, Vera.TestBench.run_active, if_pos rfl,
    Vera.TestBench.run_always_output, rx_after]
  show (rxStep p _ _ _).next = _
  rw [(step_eq _ i).2]

private theorem sound_main (s : Signals N p) (w : Wires N p) (e : Events N p) (st : State N p)
    (c : ErrorCause) (hno : c ∉ (result s w).errors) :
    ClausesForCauseHold c p s (withProducedWires w (result s w))
      (withProducedEvents e (result s w)) (withProducedState st (result s w)) := by
  rw [clauses_iff]
  rw [Vera.TestBench.not_mem_run_errors_ending] at hno
  intro epoch he
  have h := (not_reportsEnding_iff _ _ c).mp (hno epoch he)
  show (∀ n, clauseStep c ((Result.rxStep (result s w)).slice epoch n)
      (((Result.rx (result s w)).slice epoch).after n) = true) ∧
    (_ → finalOk ((Result.rx (result s w)).slice epoch).final c = true)
  rw [rxStep_slice (s := s) (w := w) he, rx_slice (s := s) (w := w) he]
  exact h

private theorem complete_main (s : Signals N p) (w : Wires N p) (e : Events N p)
    (st : State N p) (c : ErrorCause)
    (hholds : ClausesForCauseHold c p s (withProducedWires w (result s w))
      (withProducedEvents e (result s w)) (withProducedState st (result s w))) :
    c ∉ (result s w).errors := by
  rw [clauses_iff] at hholds
  rw [Vera.TestBench.not_mem_run_errors_ending]
  intro epoch he
  refine (not_reportsEnding_iff _ _ c).mpr ?_
  have h := hholds epoch he
  change (∀ n, clauseStep c ((Result.rxStep (result s w)).slice epoch n)
      (((Result.rx (result s w)).slice epoch).after n) = true) ∧
    (_ → finalOk ((Result.rx (result s w)).slice epoch).final c = true) at h
  rw [rxStep_slice (s := s) (w := w) he, rx_slice (s := s) (w := w) he] at h
  exact h

/-! ## Outputs -/

/-- Cycle `n`'s outputs are the spec's wires, events and state there. -/
private theorem output_spec (X : Temporal.Trace M (CycleInput p)) (n : Fin M) :
    ((impl p).step ((impl p).stateBefore X n) (X n)).output =
      { rxIn := rxInT X n
        rxStep := stepT X n
        rxcSlot := User.Impl.RxModel.rxcSlotOf (stepT X n)
        rxEnd := fun j => (stepT X n).checks.ends[j.val]?
        prxCycle := (stepT X n).checks.prxCov
        rxcBeat := rxcBeatCov p (X n).cfg (rxInT X n) (stepT X n)
        rxcEop := fun j => (rxcEopCovs p (rxInT X n))[j.val]?
        rxSopLatency := fun j => (rxSopLatencyCovs (stepT X n))[j.val]?
        rx := (stepT X n).next : Produced p } := by
  obtain ⟨h1, h2⟩ := step_eq X n
  show { rxIn := rxInOf p (X n) ((impl p).stateBefore X n).cycle
         rxStep := rxStep p (X n).cfg ((impl p).stateBefore X n).rx
           (rxInOf p (X n) ((impl p).stateBefore X n).cycle)
         rxcSlot := User.Impl.RxModel.rxcSlotOf (rxStep p (X n).cfg ((impl p).stateBefore X n).rx
           (rxInOf p (X n) ((impl p).stateBefore X n).cycle))
         rxEnd := fun j => (rxStep p (X n).cfg ((impl p).stateBefore X n).rx
           (rxInOf p (X n) ((impl p).stateBefore X n).cycle)).checks.ends[j.val]?
         prxCycle := (rxStep p (X n).cfg ((impl p).stateBefore X n).rx
           (rxInOf p (X n) ((impl p).stateBefore X n).cycle)).checks.prxCov
         rxcBeat := rxcBeatCov p (X n).cfg (rxInOf p (X n) ((impl p).stateBefore X n).cycle)
           (rxStep p (X n).cfg ((impl p).stateBefore X n).rx
             (rxInOf p (X n) ((impl p).stateBefore X n).cycle))
         rxcEop := fun j =>
           (rxcEopCovs p (rxInOf p (X n) ((impl p).stateBefore X n).cycle))[j.val]?
         rxSopLatency := fun j => (rxSopLatencyCovs (rxStep p (X n).cfg
           ((impl p).stateBefore X n).rx (rxInOf p (X n) ((impl p).stateBefore X n).cycle)))[j.val]?
         rx := (rxStep p (X n).cfg ((impl p).stateBefore X n).rx
           (rxInOf p (X n) ((impl p).stateBefore X n).cycle)).next : Produced p } = _
  rw [h2, h1]

private theorem observe_main (s : Signals N p) (w : Wires N p) (e : Events N p)
    (st : State N p) :
    let r := result s w
    let w' := withProducedWires w r
    let e' := withProducedEvents e r
    let st' := withProducedState st r
    designSpec.WireHolds .rxIn s w' e' st' ∧
      designSpec.WireHolds .rxStep s w' e' st' ∧
      designSpec.EventHolds .rxcSlot s w' e' st' ∧
      designSpec.EventHolds .rxEnd s w' e' st' ∧
      designSpec.EventHolds .prxCycle s w' e' st' ∧
      designSpec.EventHolds .rxcBeat s w' e' st' ∧
      designSpec.EventHolds .rxcEop s w' e' st' ∧
      designSpec.EventHolds .rxSopLatency s w' e' st' ∧
      designSpec.StateHolds .rx s w' e' st' := by
  intro r w' e' st'
  refine ⟨fun epoch he => rxIn_slice (s := s) (w := w) he, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · intro epoch he
    show (Result.rxStep (result s w)).slice epoch = fun n =>
      rxStep p (w.cfg.slice epoch n) (((Result.rx (result s w)).slice epoch).before n)
        ((Result.rxIn (result s w)).slice epoch n)
    rw [rxStep_slice (s := s) (w := w) he, rx_slice (s := s) (w := w) he,
      rxIn_slice (s := s) (w := w) he]
    rfl
  · intro epoch he
    show (fun n => ((result s w).output (epoch.get n)).rxcSlot) = fun n =>
      User.Impl.RxModel.rxcSlotOf ((Result.rxStep (result s w)).slice epoch n)
    rw [rxStep_slice (s := s) (w := w) he]
    funext n
    rw [output_on (s := s) (w := w) he, output_spec]
  · intro epoch he
    show (fun j n => ((result s w).output (epoch.get n)).rxEnd j) = fun j n =>
      ((Result.rxStep (result s w)).slice epoch n).checks.ends[j.val]?
    rw [rxStep_slice (s := s) (w := w) he]
    funext j n
    rw [output_on (s := s) (w := w) he, output_spec]
  · intro epoch he
    show (fun n => ((result s w).output (epoch.get n)).prxCycle) = fun n =>
      ((Result.rxStep (result s w)).slice epoch n).checks.prxCov
    rw [rxStep_slice (s := s) (w := w) he]
    funext n
    rw [output_on (s := s) (w := w) he, output_spec]
  · intro epoch he
    show (fun n => ((result s w).output (epoch.get n)).rxcBeat) = fun n =>
      rxcBeatCov p (w.cfg.slice epoch n) ((Result.rxIn (result s w)).slice epoch n)
        ((Result.rxStep (result s w)).slice epoch n)
    rw [rxIn_slice (s := s) (w := w) he, rxStep_slice (s := s) (w := w) he]
    funext n
    rw [output_on (s := s) (w := w) he, output_spec]
    rfl
  · intro epoch he
    show (fun j n => ((result s w).output (epoch.get n)).rxcEop j) = fun j n =>
      (rxcEopCovs p ((Result.rxIn (result s w)).slice epoch n))[j.val]?
    rw [rxIn_slice (s := s) (w := w) he]
    funext j n
    rw [output_on (s := s) (w := w) he, output_spec]
  · intro epoch he
    show (fun j n => ((result s w).output (epoch.get n)).rxSopLatency j) = fun j n =>
      (rxSopLatencyCovs ((Result.rxStep (result s w)).slice epoch n))[j.val]?
    rw [rxStep_slice (s := s) (w := w) he]
    funext j n
    rw [output_on (s := s) (w := w) he, output_spec]
  · intro epoch he
    show (Result.rx (result s w)).slice epoch =
      Temporal.StateTrace.scan (RxState.init p) (fun st i => (rxStep p i.1 st i.2).next)
        fun n => (w.cfg.slice epoch n, (Result.rxIn (result s w)).slice epoch n)
    rw [rx_slice (s := s) (w := w) he, rxIn_slice (s := s) (w := w) he]
    rfl

theorem correctness (p : Params) :
    Correctness (User.Impl.RxModel.implementation p) where
  observe signals wires events state := observe_main signals wires events state
  sound signals wires events state cause := sound_main signals wires events state cause
  complete signals wires events state cause := complete_main signals wires events state cause

end mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.RxModel
