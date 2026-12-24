import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.TxModel
import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.TxModel
import Vera2.TestBench.Runtime.Facts

/-!
# TX model certificate

On each operational stretch the model's state entering cycle k holds the
spec's `tx` state before cycle k (the scan of `txStep` over the stretch), the
cycle index k, and the last `reqHistLen` requests (`Inv`). So each cycle's
`txIn` and `txStep` outputs are the spec's wires, the events and the state
follow, and the per-cycle verdicts `stepOk` and the end verdicts `finalOk` are
the clauses' predicates.
-/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.TxModel

open Generated.Proof.TxModel
open Generated.Impl.TxModel
open User.Impl.TxModel (txInOf stepOk stepCauses stepErrors finalOk finalCauses finalErrors
  reqHistLen reqBackNow)

variable {N M : Nat} {p : Params}

private abbrev impl (p : Params) := User.Impl.TxModel.implementation p

/-- The model's cycle inputs, as the generated runner builds them. -/
private def cycles (signals : Signals N p) (wires : Wires N p) :
    Temporal.Trace N (CycleInput p) :=
  fun n => {
      txc_vld := signals.txc_vld n
      txc_port := signals.txc_port n
      txc_seg_vld := signals.txc_seg_vld n
      txc_sop := signals.txc_sop n
      txc_eop := signals.txc_eop n
      txc_eop_bytes := signals.txc_eop_bytes n
      txc_fcs_ctrl := signals.txc_fcs_ctrl n
      txc_data := signals.txc_data n
      ram_we := signals.ram_we n
      ram_waddr := signals.ram_waddr n
      ram_wdata := signals.ram_wdata n
      ram_re := signals.ram_re n
      ram_raddr := signals.ram_raddr n
      ram_rdata := signals.ram_rdata n
      ram_uerr := signals.ram_uerr n
      ptx_vld := signals.ptx_vld n
      ptx_port := signals.ptx_port n
      ptx_d := signals.ptx_d n
      ptx_c := signals.ptx_c n
      stat_txw_vld := signals.stat_txw_vld n
      stat_txw_port := signals.stat_txw_port n
      stat_txw_kind := signals.stat_txw_kind n
      stat_txw_len := signals.stat_txw_len n
      stat_txw_mc := signals.stat_txw_mc n
      stat_txw_bc := signals.stat_txw_bc n
      stat_txr_vld := signals.stat_txr_vld n
      stat_txr_port := signals.stat_txr_port n
      stat_txr_kind := signals.stat_txr_kind n
      stat_txr_len := signals.stat_txr_len n
      stat_txr_mc := signals.stat_txr_mc n
      stat_txr_bc := signals.stat_txr_bc n
      txc_bp := signals.txc_bp n
      err_txw_vld := signals.err_txw_vld n
      err_txw_port := signals.err_txw_port n
      err_txw_code := signals.err_txw_code n
      err_txr_vld := signals.err_txr_vld n
      err_txr_port := signals.err_txr_port n
      err_txr_code := signals.err_txr_code n
      err_txr_addr := signals.err_txr_addr n
      ptx_req_vld := signals.ptx_req_vld n
      ptx_req_port := signals.ptx_req_port n
      cfg := wires.cfg n
      operationalActive := wires.operationalActive n
    }

private abbrev result (s : Signals N p) (w : Wires N p) :=
  Vera.TestBench.run (impl p) false w.operationalActive (cycles s w)

/-! ## The spec's model on one stretch -/

private theorem traceAt?_lt {α : Type} (t : Temporal.Trace M α) {i : Nat} (h : i < M) :
    traceAt? t i = some (t ⟨i, h⟩) := dif_pos h

/-- The `txIn` wire of a stretch. -/
private def txInT (X : Temporal.Trace M (CycleInput p)) : Temporal.Trace M TxIn :=
  fun m => txInOf p (X m) m.val

/-- The spec's `tx` state on a stretch. -/
private def txT (X : Temporal.Trace M (CycleInput p)) : Temporal.StateTrace M TxState :=
  Temporal.StateTrace.scan (TxState.init p) (fun st i => (txStep p i.1 st i.2).next)
    fun m => ((X m).cfg, txInT X m)

/-- The `txStep` wire of a stretch. -/
private def stepT (X : Temporal.Trace M (CycleInput p)) : Temporal.Trace M TxStep :=
  fun m => txStep p (X m).cfg ((txT X).before m) (txInT X m)

/-- The request samples of a stretch. -/
private def reqT (X : Temporal.Trace M (CycleInput p)) :
    Temporal.Trace M (Bool × BitVec portW) :=
  fun m => ((X m).ptx_req_vld, (X m).ptx_req_port)

/-- A history holds the samples of the `k` cycles before, most recent first, as
far as `reqHistLen` goes. -/
private def HistOk (p : Params) (h : List (Bool × BitVec portW))
    (t : Temporal.Trace M (Bool × BitVec portW)) (k : Nat) : Prop :=
  ∀ j < reqHistLen p, h[j]? = if j < k then traceAt? t (k - 1 - j) else none

/-- The state entering cycle `k` of a stretch. -/
private structure Inv (X : Temporal.Trace M (CycleInput p)) (k : Nat) (hk : k ≤ M)
    (st : User.Impl.TxModel.State p) : Prop where
  tx : st.tx = txT X ⟨k, by omega⟩
  cycle : st.cycle = k
  req : HistOk p st.reqHist (reqT X) k

private theorem histOk_push (t : Temporal.Trace M (Bool × BitVec portW))
    {h : List (Bool × BitVec portW)} {k : Nat} (hk : k < M) (hh : HistOk p h t k) :
    HistOk p ((t ⟨k, hk⟩ :: h).take (reqHistLen p)) t (k + 1) := by
  intro j hj
  rw [List.getElem?_take, if_pos hj]
  cases j with
  | zero => simp [traceAt?_lt t hk]
  | succ j =>
    rw [List.getElem?_cons_succ, hh j (by omega)]
    by_cases hjk : j < k
    · rw [if_pos hjk, if_pos (by omega)]
      congr 1
      omega
    · rw [if_neg hjk, if_neg (by omega)]

private theorem inv_stateBefore (X : Temporal.Trace M (CycleInput p)) :
    ∀ k (hk : k ≤ M), Inv X k hk ((impl p).stateBefore X k)
  | 0, _ => ⟨rfl, rfl, fun j _ => by show ([] : List (Bool × BitVec portW))[j]? = _; simp⟩
  | k + 1, hk => by
    have ih := inv_stateBefore X k (by omega)
    rw [Vera.TestBench.Implementation.stateBefore_succ _ _ (show k < M by omega)]
    exact
      { tx := by
          show (txStep p (X ⟨k, _⟩).cfg ((impl p).stateBefore X k).tx
            (txInOf p (X ⟨k, _⟩) ((impl p).stateBefore X k).cycle)).next = _
          rw [ih.tx, ih.cycle]
          exact (Temporal.StateTrace.scan_after (TxState.init p)
            (fun st i => (txStep p i.1 st i.2).next)
            (fun m => ((X m).cfg, txInT X m)) (⟨k, by omega⟩ : Fin M)).symm
        cycle := by
          show ((impl p).stateBefore X k).cycle + 1 = k + 1
          rw [ih.cycle]
        req := histOk_push (reqT X) (by omega) ih.req }

private theorem inv_at (X : Temporal.Trace M (CycleInput p)) (n : Fin M) :
    Inv X n.val (Nat.le_of_lt n.isLt) ((impl p).stateBefore X n) :=
  inv_stateBefore X n.val (Nat.le_of_lt n.isLt)

/-- Cycle `n`'s step of the model is the spec's: its `txIn`, its `txStep`. -/
private theorem step_eq (X : Temporal.Trace M (CycleInput p)) (n : Fin M) :
    txInOf p (X n) ((impl p).stateBefore X n).cycle = txInT X n ∧
      txStep p (X n).cfg ((impl p).stateBefore X n).tx
        (txInOf p (X n) ((impl p).stateBefore X n).cycle) = stepT X n := by
  have hinv := inv_at X n
  rw [hinv.cycle, hinv.tx]
  exact ⟨rfl, rfl⟩

/-- `reqBack` read from a history. -/
private theorem reqBack_eq (X : Temporal.Trace M (CycleInput p)) {h : List (Bool × BitVec portW)}
    {n : Fin M} (hh : HistOk p h (reqT X) n.val) {j : Nat} (hj : j ≤ reqHistLen p) :
    reqBackNow ((X n).ptx_req_vld, (X n).ptx_req_port) h j =
      reqBack (fun m => (X m).ptx_req_vld) (fun m => (X m).ptx_req_port) n j := by
  unfold reqBackNow reqBack
  by_cases h0 : j = 0
  · subst h0
    simp [traceAt?_lt _ n.isLt]
  · rw [if_neg h0, hh (j - 1) (by omega)]
    by_cases hjn : j ≤ n.val
    · have hlt : n.val - j < M := by omega
      rw [if_pos (by omega), if_pos hjn, traceAt?_lt _ hlt, traceAt?_lt _ hlt,
        show n.val - 1 - (j - 1) = n.val - j by omega, traceAt?_lt _ hlt]
      rfl
    · rw [if_neg (by omega), if_neg hjn]


/-! ## Verdicts -/

private theorem mem_step_errors (X : Temporal.Trace M (CycleInput p)) (n : Fin M)
    (c : ErrorCause) :
    c ∈ ((impl p).step ((impl p).stateBefore X n) (X n)).errors ↔
      stepOk p (txInT X n) (stepT X n) c = false := by
  change c ∈ stepErrors p (txInOf p (X n) ((impl p).stateBefore X n).cycle)
    (txStep p (X n).cfg ((impl p).stateBefore X n).tx
      (txInOf p (X n) ((impl p).stateBefore X n).cycle)) ↔ _
  rw [(step_eq X n).2, (step_eq X n).1]
  unfold stepErrors
  rw [List.mem_filter, Bool.not_eq_true']
  refine ⟨And.right, fun h => ⟨?_, h⟩⟩
  cases c <;> first | (simp [stepCauses]; done) | exact Bool.noConfusion h

private theorem mem_finish_errors (st : (impl p).State) (c : ErrorCause) :
    c ∈ ((impl p).finish st).errors ↔ finalOk (User.Impl.TxModel.State.tx st) c = false := by
  change c ∈ finalErrors (User.Impl.TxModel.State.tx st) ↔ _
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
      (∀ n, stepOk p (txInT X n) (stepT X n) c = true) ∧
        (b = true → finalOk (txT X).final c = true) := by
  unfold Vera.TestBench.Implementation.ReportsEnding
  rw [not_or, not_exists]
  apply and_congr
  · exact forall_congr' fun n => by rw [mem_step_errors]; simp
  · cases b
    · simp [impl, User.Impl.TxModel.implementation, User.Impl.TxModel.cancel]
    · simp only [if_true, mem_finish_errors, (inv_stateBefore X M (Nat.le_refl M)).tx]
      simp
      rfl

/-- Each cause's clauses, on each stretch: per cycle and at the end. -/
private theorem clauses_iff (s : Signals N p) (w : Wires N p) (e : Events N p)
    (st : State N p) (c : ErrorCause) :
    ClausesForCauseHold c p s w e st ↔
      ∀ epoch ∈ Temporal.Trace.epochs w.operationalActive,
        (∀ n, stepOk p (w.txIn.slice epoch n) (w.txStep.slice epoch n) c = true) ∧
          (decide (epoch.start + epoch.length = N) = true →
            finalOk (st.tx.slice epoch).final c = true) := by
  cases c
  case txIncomplete | statTxIncomplete | errTxIncomplete =>
    exact forall₂_congr fun _ _ => (and_iff_right fun _ => rfl).symm
  case clientBeat | clientOverflow | ramReturn | txEnableChange | ramWrite | txOverflow
      | ramRead | ramReadPort | ptxEncoding | ptxGap | ptxStart | ptxFrame | ptxFrameLength | ptxUnderrun
      | statTxEvent | statTxMismatch | errTxEvent | errTxMismatch =>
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

private theorem txIn_slice {s : Signals N p} {w : Wires N p} {epoch : Temporal.Epoch N}
    (he : epoch ∈ Temporal.Trace.epochs w.operationalActive) :
    (Result.txIn (result s w)).slice epoch = txInT ((cycles s w).slice epoch) := by
  funext n
  show ((result s w).output (epoch.get n)).txIn = _
  rw [output_on he]
  exact (step_eq _ n).1

private theorem txStep_slice {s : Signals N p} {w : Wires N p} {epoch : Temporal.Epoch N}
    (he : epoch ∈ Temporal.Trace.epochs w.operationalActive) :
    (Result.txStep (result s w)).slice epoch = stepT ((cycles s w).slice epoch) := by
  funext n
  show ((result s w).output (epoch.get n)).txStep = _
  rw [output_on he]
  exact (step_eq _ n).2

private theorem tx_slice {s : Signals N p} {w : Wires N p} {epoch : Temporal.Epoch N}
    (he : epoch ∈ Temporal.Trace.epochs w.operationalActive) :
    (Result.tx (result s w)).slice epoch = txT ((cycles s w).slice epoch) := by
  unfold Result.tx
  rw [Vera.TestBench.stateTrace_run_on_epoch _ _ _ _ he]
  funext b
  refine Fin.cases rfl (fun i => ?_) b
  show (Vera.TestBench.Result.stateTrace _ _ _).after i = (txT _).after i
  rw [Vera.TestBench.Result.stateTrace_after, Vera.TestBench.run_active, if_pos rfl,
    Vera.TestBench.run_always_output]
  show (txStep p _ _ _).next = _
  rw [(step_eq _ i).2]
  exact (Temporal.StateTrace.scan_after (TxState.init p) (fun st i => (txStep p i.1 st i.2).next)
    (fun m => (((cycles s w).slice epoch m).cfg, txInT ((cycles s w).slice epoch) m)) i).symm

private theorem sound_main (s : Signals N p) (w : Wires N p) (e : Events N p) (st : State N p)
    (c : ErrorCause) (hno : c ∉ (result s w).errors) :
    ClausesForCauseHold c p s (withProducedWires w (result s w))
      (withProducedEvents e (result s w)) (withProducedState st (result s w)) := by
  rw [clauses_iff]
  rw [Vera.TestBench.not_mem_run_errors_ending] at hno
  intro epoch he
  have h := (not_reportsEnding_iff _ _ c).mp (hno epoch he)
  show (∀ n, stepOk p ((Result.txIn (result s w)).slice epoch n)
      ((Result.txStep (result s w)).slice epoch n) c = true) ∧
    (_ → finalOk ((Result.tx (result s w)).slice epoch).final c = true)
  rw [txIn_slice (s := s) (w := w) he, txStep_slice (s := s) (w := w) he,
    tx_slice (s := s) (w := w) he]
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
  change (∀ n, stepOk p ((Result.txIn (result s w)).slice epoch n)
      ((Result.txStep (result s w)).slice epoch n) c = true) ∧
    (_ → finalOk ((Result.tx (result s w)).slice epoch).final c = true) at h
  rw [txIn_slice (s := s) (w := w) he, txStep_slice (s := s) (w := w) he,
    tx_slice (s := s) (w := w) he] at h
  exact h


/-! ## Outputs -/

/-- The requests `j` cycles back on a stretch. -/
private abbrev backT (X : Temporal.Trace M (CycleInput p)) (n : Fin M) (j : Nat) :=
  reqBack (fun m => (X m).ptx_req_vld) (fun m => (X m).ptx_req_port) n j

/-- Cycle `n`'s outputs are the spec's wires, events and state there. -/
private theorem output_spec (X : Temporal.Trace M (CycleInput p)) (n : Fin M) :
    ((impl p).step ((impl p).stateBefore X n) (X n)).output =
      { txIn := txInT X n
        txStep := stepT X n
        ptxSlot := User.Impl.TxModel.ptxSlotOf (txInT X n) (stepT X n)
        txBeat := txBeatCov p (X n).cfg (txInT X n)
        txEop := fun j => (txEopCovs p (txInT X n))[j.val]?
        txFrame := fun j => ((stepT X n).checks.frames.map (·.cov))[j.val]?
        txStart := fun j => (stepT X n).checks.startCov[j.val]?
        ptxSkip := ptxSkipOf p (X n).cfg n.val ((txT X).before n) (backT X n p.PCS_RTN_DLY)
          (backT X n (p.PCS_RTN_DLY + p.MAX_PORTS))
        ptxAnswer := ptxAnswerCov p (X n).cfg (txInT X n) (stepT X n)
        tx := (stepT X n).next : Produced p } := by
  have hinv := inv_at X n
  obtain ⟨h1, h2⟩ := step_eq X n
  show { txIn := txInOf p (X n) ((impl p).stateBefore X n).cycle
         txStep := txStep p (X n).cfg ((impl p).stateBefore X n).tx
           (txInOf p (X n) ((impl p).stateBefore X n).cycle)
         ptxSlot := User.Impl.TxModel.ptxSlotOf
           (txInOf p (X n) ((impl p).stateBefore X n).cycle)
           (txStep p (X n).cfg ((impl p).stateBefore X n).tx
             (txInOf p (X n) ((impl p).stateBefore X n).cycle))
         txBeat := txBeatCov p (X n).cfg (txInOf p (X n) ((impl p).stateBefore X n).cycle)
         txEop := fun j =>
           (txEopCovs p (txInOf p (X n) ((impl p).stateBefore X n).cycle))[j.val]?
         txFrame := fun j => ((txStep p (X n).cfg ((impl p).stateBefore X n).tx
           (txInOf p (X n) ((impl p).stateBefore X n).cycle)).checks.frames.map (·.cov))[j.val]?
         txStart := fun j => (txStep p (X n).cfg ((impl p).stateBefore X n).tx
           (txInOf p (X n) ((impl p).stateBefore X n).cycle)).checks.startCov[j.val]?
         ptxSkip := ptxSkipOf p (X n).cfg ((impl p).stateBefore X n).cycle
           ((impl p).stateBefore X n).tx
           (reqBackNow ((X n).ptx_req_vld, (X n).ptx_req_port) ((impl p).stateBefore X n).reqHist
             p.PCS_RTN_DLY)
           (reqBackNow ((X n).ptx_req_vld, (X n).ptx_req_port) ((impl p).stateBefore X n).reqHist
             (p.PCS_RTN_DLY + p.MAX_PORTS))
         ptxAnswer := ptxAnswerCov p (X n).cfg (txInOf p (X n) ((impl p).stateBefore X n).cycle)
           (txStep p (X n).cfg ((impl p).stateBefore X n).tx
             (txInOf p (X n) ((impl p).stateBefore X n).cycle))
         tx := (txStep p (X n).cfg ((impl p).stateBefore X n).tx
           (txInOf p (X n) ((impl p).stateBefore X n).cycle)).next : Produced p } = _
  rw [h2, h1, reqBack_eq X hinv.req (Nat.le_add_right _ _),
    reqBack_eq X hinv.req (j := p.PCS_RTN_DLY + p.MAX_PORTS) (Nat.le_refl _),
    hinv.cycle, hinv.tx]
  rfl


private theorem observe_main (s : Signals N p) (w : Wires N p) (e : Events N p)
    (st : State N p) :
    let r := result s w
    let w' := withProducedWires w r
    let e' := withProducedEvents e r
    let st' := withProducedState st r
    designSpec.WireHolds .txIn s w' e' st' ∧
      designSpec.WireHolds .txStep s w' e' st' ∧
      designSpec.EventHolds .ptxSlot s w' e' st' ∧
      designSpec.EventHolds .txBeat s w' e' st' ∧
      designSpec.EventHolds .txEop s w' e' st' ∧
      designSpec.EventHolds .txFrame s w' e' st' ∧
      designSpec.EventHolds .txStart s w' e' st' ∧
      designSpec.EventHolds .ptxSkip s w' e' st' ∧
      designSpec.EventHolds .ptxAnswer s w' e' st' ∧
      designSpec.StateHolds .tx s w' e' st' := by
  intro r w' e' st'
  refine ⟨fun epoch he => txIn_slice (s := s) (w := w) he, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · intro epoch he
    show (Result.txStep (result s w)).slice epoch = fun n =>
      txStep p (w.cfg.slice epoch n) (((Result.tx (result s w)).slice epoch).before n)
        ((Result.txIn (result s w)).slice epoch n)
    rw [txStep_slice (s := s) (w := w) he, tx_slice (s := s) (w := w) he,
      txIn_slice (s := s) (w := w) he]
    rfl
  · intro epoch he
    show (fun n => ((result s w).output (epoch.get n)).ptxSlot) = fun n =>
      User.Impl.TxModel.ptxSlotOf ((Result.txIn (result s w)).slice epoch n)
        ((Result.txStep (result s w)).slice epoch n)
    rw [txStep_slice (s := s) (w := w) he, txIn_slice (s := s) (w := w) he]
    funext n
    rw [output_on (s := s) (w := w) he, output_spec]
  · intro epoch he
    show (fun n => ((result s w).output (epoch.get n)).txBeat) = fun n =>
      txBeatCov p (w.cfg.slice epoch n) ((Result.txIn (result s w)).slice epoch n)
    rw [txIn_slice (s := s) (w := w) he]
    funext n
    rw [output_on (s := s) (w := w) he, output_spec]
    rfl
  · intro epoch he
    show (fun j n => ((result s w).output (epoch.get n)).txEop j) = fun j n =>
      (txEopCovs p ((Result.txIn (result s w)).slice epoch n))[j.val]?
    rw [txIn_slice (s := s) (w := w) he]
    funext j n
    rw [output_on (s := s) (w := w) he, output_spec]
  · intro epoch he
    show (fun j n => ((result s w).output (epoch.get n)).txFrame j) = fun j n =>
      (((Result.txStep (result s w)).slice epoch n).checks.frames.map (·.cov))[j.val]?
    rw [txStep_slice (s := s) (w := w) he]
    funext j n
    rw [output_on (s := s) (w := w) he, output_spec]
  · intro epoch he
    show (fun j n => ((result s w).output (epoch.get n)).txStart j) = fun j n =>
      ((Result.txStep (result s w)).slice epoch n).checks.startCov[j.val]?
    rw [txStep_slice (s := s) (w := w) he]
    funext j n
    rw [output_on (s := s) (w := w) he, output_spec]
  · intro epoch he
    show (fun n => ((result s w).output (epoch.get n)).ptxSkip) = fun n =>
      ptxSkipOf p (w.cfg.slice epoch n) n.val (((Result.tx (result s w)).slice epoch).before n)
        (backT ((cycles s w).slice epoch) n p.PCS_RTN_DLY)
        (backT ((cycles s w).slice epoch) n (p.PCS_RTN_DLY + p.MAX_PORTS))
    rw [tx_slice (s := s) (w := w) he]
    funext n
    rw [output_on (s := s) (w := w) he, output_spec]
    rfl
  · intro epoch he
    show (fun n => ((result s w).output (epoch.get n)).ptxAnswer) = fun n =>
      ptxAnswerCov p (w.cfg.slice epoch n) ((Result.txIn (result s w)).slice epoch n)
        ((Result.txStep (result s w)).slice epoch n)
    rw [txIn_slice (s := s) (w := w) he, txStep_slice (s := s) (w := w) he]
    funext n
    rw [output_on (s := s) (w := w) he, output_spec]
    rfl
  · intro epoch he
    show (Result.tx (result s w)).slice epoch =
      Temporal.StateTrace.scan (TxState.init p) (fun st i => (txStep p i.1 st i.2).next)
        fun n => (w.cfg.slice epoch n, (Result.txIn (result s w)).slice epoch n)
    rw [tx_slice (s := s) (w := w) he, txIn_slice (s := s) (w := w) he]
    rfl

theorem correctness (p : Params) :
    Correctness (User.Impl.TxModel.implementation p) where
  observe signals wires events state := observe_main signals wires events state
  sound signals wires events state cause := sound_main signals wires events state cause
  complete signals wires events state cause := complete_main signals wires events state cause

end mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.TxModel
