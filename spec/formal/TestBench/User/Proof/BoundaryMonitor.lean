import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.BoundaryMonitor
import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.BoundaryMonitor
import Vera2.TestBench.Runtime.Facts

/-!
# Boundary monitor certificate

Every clause the monitor owns reads only signals and the `cfg` wire on its
stretch, at one cycle and at most `histLen` cycles before. The monitor's state
entering cycle k of a stretch holds the stretch's previous configuration and
txc_bp and the last `histLen` request and IF-PRX samples (`Inv`), so each
per-cycle verdict `stepOk` is the clause's predicate at that cycle
(`stepOk_eq`), and each output is the spec's wire or event at that cycle.
-/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.BoundaryMonitor

open Generated.Proof.BoundaryMonitor
open Generated.Impl.BoundaryMonitor
open User.Impl.BoundaryMonitor (cfgOf stepOk stepCauses stepErrors histLen sampleBack Sample)

variable {N M : Nat} {p : Params}

private abbrev impl (p : Params) := User.Impl.BoundaryMonitor.implementation p

/-- The monitor's cycle inputs, as the generated runner builds them. -/
private def cycles (signals : Signals N p) (wires : Wires N p) :
    Temporal.Trace N (CycleInput p) :=
  fun n => {
      cfg_port_en_tx := fun index0 => signals.cfg_port_en_tx index0 n
      cfg_port_en_rx := fun index0 => signals.cfg_port_en_rx index0 n
      cfg_port_rst := fun index0 => signals.cfg_port_rst index0 n
      cfg_port_speed := fun index0 => signals.cfg_port_speed index0 n
      cfg_tx_df_base := fun index0 => signals.cfg_tx_df_base index0 n
      cfg_tx_df_size := fun index0 => signals.cfg_tx_df_size index0 n
      cfg_stream_thres := fun index0 => signals.cfg_stream_thres index0 n
      cfg_bp_xoff_thres := fun index0 => signals.cfg_bp_xoff_thres index0 n
      cfg_bp_xon_thres := fun index0 => signals.cfg_bp_xon_thres index0 n
      cfg_max_pkt_bytes := fun index0 => signals.cfg_max_pkt_bytes index0 n
      cfg_mac_sa := fun index0 => signals.cfg_mac_sa index0 n
      cfg_promisc := fun index0 => signals.cfg_promisc index0 n
      cfg_mc_rx_en := fun index0 => signals.cfg_mc_rx_en index0 n
      cfg_mc_list_vld := fun index0 => signals.cfg_mc_list_vld index0 n
      cfg_mc_list_addr := fun index0 => signals.cfg_mc_list_addr index0 n
      cfg_addr_check_en := fun index0 => signals.cfg_addr_check_en index0 n
      cfg_drop_bad_sfd := fun index0 => signals.cfg_drop_bad_sfd index0 n
      cfg_drop_ctl := fun index0 => signals.cfg_drop_ctl index0 n
      pcs_map_member := fun index0 => signals.pcs_map_member index0 n
      txc_vld := signals.txc_vld n
      txc_port := signals.txc_port n
      txc_seg_vld := signals.txc_seg_vld n
      txc_sop := signals.txc_sop n
      ptx_vld := signals.ptx_vld n
      ptx_port := signals.ptx_port n
      ptx_d := signals.ptx_d n
      ptx_c := signals.ptx_c n
      prx_vld := signals.prx_vld n
      prx_port := signals.prx_port n
      prx_d := signals.prx_d n
      prx_c := signals.prx_c n
      rxc_vld := signals.rxc_vld n
      rxc_port := signals.rxc_port n
      rxc_seg_vld := signals.rxc_seg_vld n
      rxc_sop := signals.rxc_sop n
      txc_bp := signals.txc_bp n
      stat_txw_vld := signals.stat_txw_vld n
      stat_txw_port := signals.stat_txw_port n
      stat_txw_kind := signals.stat_txw_kind n
      stat_txr_vld := signals.stat_txr_vld n
      stat_txr_port := signals.stat_txr_port n
      stat_txr_kind := signals.stat_txr_kind n
      stat_txr_mc := signals.stat_txr_mc n
      stat_txr_bc := signals.stat_txr_bc n
      stat_rxd_vld := signals.stat_rxd_vld n
      stat_rxd_port := signals.stat_rxd_port n
      stat_rxd_n_runt := signals.stat_rxd_n_runt n
      stat_rxd_n_dis := signals.stat_rxd_n_dis n
      err_txw_vld := signals.err_txw_vld n
      err_txw_port := signals.err_txw_port n
      err_txw_code := signals.err_txw_code n
      err_txr_vld := signals.err_txr_vld n
      err_txr_port := signals.err_txr_port n
      err_txr_code := signals.err_txr_code n
      err_rx_vld := signals.err_rx_vld n
      err_rx_port := signals.err_rx_port n
      err_rx_code := signals.err_rx_code n
      err_core_vld := signals.err_core_vld n
      err_core_port := signals.err_core_port n
      err_core_code := signals.err_core_code n
      ptx_req_vld := signals.ptx_req_vld n
      ptx_req_port := signals.ptx_req_port n
      rxc_eop := signals.rxc_eop n
      rxc_err_cause := signals.rxc_err_cause n
      stat_rx_vld := signals.stat_rx_vld n
      stat_rx_cause := signals.stat_rx_cause n
      stat_rxd_n_lost := signals.stat_rxd_n_lost n
      operationalActive := wires.operationalActive n
    }

/-! ## Traces of one stretch -/

private theorem traceAt?_lt {α : Type} (t : Temporal.Trace M α) {i : Nat} (h : i < M) :
    traceAt? t i = some (t ⟨i, h⟩) := dif_pos h

/-- The request samples of a stretch. -/
private def reqT (X : Temporal.Trace M (CycleInput p)) : Temporal.Trace M Sample :=
  fun m => ((X m).ptx_req_vld, (X m).ptx_req_port)

/-- The IF-PRX samples of a stretch. -/
private def prxT (X : Temporal.Trace M (CycleInput p)) : Temporal.Trace M Sample :=
  fun m => ((X m).prx_vld, (X m).prx_port)

/-- The `cfg` wire of a stretch. -/
private def cfgT (X : Temporal.Trace M (CycleInput p)) : Temporal.Trace M (List PortCfg) :=
  fun m => cfgOf p (X m)

/-- A history holds the samples of the `k` cycles before, most recent first, as
far as `histLen` goes. -/
private def HistOk (p : Params) (h : List Sample) (t : Temporal.Trace M Sample) (k : Nat) :
    Prop :=
  ∀ j < histLen p, h[j]? = if j < k then traceAt? t (k - 1 - j) else none

/-- The state entering cycle `k` of a stretch. -/
private structure Inv (X : Temporal.Trace M (CycleInput p)) (k : Nat)
    (st : User.Impl.BoundaryMonitor.State p) : Prop where
  cycle : st.cycle = k
  prevCfg : st.prevCfg = if k = 0 then none else traceAt? (cfgT X) (k - 1)
  prevBp : st.prevBp = if k = 0 then none else traceAt? (fun m => (X m).txc_bp) (k - 1)
  req : HistOk p st.reqHist (reqT X) k
  prx : HistOk p st.prxHist (prxT X) k

private theorem histOk_nil (t : Temporal.Trace M Sample) : HistOk p [] t 0 := by
  intro j _
  simp

private theorem histOk_push (t : Temporal.Trace M Sample) {h : List Sample} {k : Nat}
    (hk : k < M) (hh : HistOk p h t k) :
    HistOk p ((t ⟨k, hk⟩ :: h).take (histLen p)) t (k + 1) := by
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
    ∀ k ≤ M, Inv X k ((impl p).stateBefore X k)
  | 0, _ => ⟨rfl, rfl, rfl, histOk_nil _, histOk_nil _⟩
  | k + 1, hk => by
    have ih := inv_stateBefore X k (by omega)
    rw [Vera.TestBench.Implementation.stateBefore_succ _ _ (by omega)]
    exact
      { cycle := by
          show ((impl p).stateBefore X k).cycle + 1 = k + 1
          rw [ih.cycle]
        prevCfg := by
          show some (cfgOf p (X ⟨k, _⟩)) = _
          simp [traceAt?_lt (cfgT X) (show k < M by omega), cfgT]
        prevBp := by
          show some (X ⟨k, _⟩).txc_bp = _
          simp [traceAt?_lt (fun m => (X m).txc_bp) (show k < M by omega)]
        req := histOk_push (reqT X) (by omega) ih.req
        prx := histOk_push (prxT X) (by omega) ih.prx }

private theorem inv_at (X : Temporal.Trace M (CycleInput p)) (n : Fin M) :
    Inv X n.val ((impl p).stateBefore X n) :=
  inv_stateBefore X n.val (Nat.le_of_lt n.isLt)

/-- A sample `j` cycles back, from a history of the cycles before `n`. -/
private theorem sampleBack_eq (t : Temporal.Trace M Sample) {h : List Sample} {n : Fin M}
    (hh : HistOk p h t n.val) {j : Nat} (hj : j ≤ histLen p) :
    sampleBack (t n) h j = if j ≤ n.val then traceAt? t (n.val - j) else none := by
  unfold sampleBack
  by_cases h0 : j = 0
  · subst h0
    simp [traceAt?_lt t n.isLt]
  · rw [if_neg h0, hh (j - 1) (by omega)]
    by_cases hjn : j ≤ n.val
    · rw [if_pos (by omega), if_pos hjn]
      congr 1
      omega
    · rw [if_neg (by omega), if_neg hjn]


/-! ## Per-cycle verdicts -/

/-- `windowCount` read from a history. -/
private theorem windowCount_eq (vld : Temporal.Trace M Bool)
    (port : Temporal.Trace M (BitVec portW)) {h : List Sample} {n : Fin M}
    (hh : HistOk p h (fun m => (vld m, port m)) n.val) :
    User.Impl.BoundaryMonitor.windowCountNow p (vld n, port n) h = windowCount p vld port n := by
  unfold User.Impl.BoundaryMonitor.windowCountNow windowCount
  apply List.countP_congr
  intro j hj
  have hjM : j < p.MAX_PORTS := List.mem_range.mp hj
  rw [sampleBack_eq (fun m => (vld m, port m)) hh
    (Nat.le_trans (Nat.le_of_lt hjM) (Nat.le_max_left _ _))]
  by_cases hjn : j ≤ n.val
  · have hlt : n.val - j < M := by omega
    simp [hjn, traceAt?_lt _ hlt]
  · simp [hjn]

/-- `calendarRateOk` read from a history. -/
private theorem calendarRate_eq (cfg : Temporal.Trace M (List PortCfg))
    (vld : Temporal.Trace M Bool) (port : Temporal.Trace M (BitVec portW))
    {h : List Sample} {n : Fin M}
    (hh : HistOk p h (fun m => (vld m, port m)) n.val) :
    User.Impl.BoundaryMonitor.calendarRateNow p (cfg n) (vld n, port n) h =
      calendarRateOk p cfg vld port n := by
  unfold User.Impl.BoundaryMonitor.calendarRateNow calendarRateOk
  rw [windowCount_eq vld port hh]

/-- `ptxAnswersOk` read from a history. -/
private theorem ptxAnswers_eq (cfg : Temporal.Trace M (List PortCfg))
    (reqVld : Temporal.Trace M Bool) (reqPort : Temporal.Trace M (BitVec portW))
    (vld : Temporal.Trace M Bool) (port : Temporal.Trace M (BitVec portW))
    {h : List Sample} {n : Fin M}
    (hh : HistOk p h (fun m => (reqVld m, reqPort m)) n.val) :
    User.Impl.BoundaryMonitor.ptxAnswersNow p (cfg n) (reqVld n, reqPort n) h (vld n) (port n) =
      ptxAnswersOk p cfg reqVld reqPort vld port n := by
  unfold User.Impl.BoundaryMonitor.ptxAnswersNow ptxAnswersOk
  rw [sampleBack_eq (fun m => (reqVld m, reqPort m)) hh (Nat.le_max_right _ _)]
  by_cases hd : p.PCS_RTN_DLY ≤ n.val
  · have hlt : n.val - p.PCS_RTN_DLY < M := by omega
    simp only [hd, if_true, traceAt?_lt _ hlt]
  · simp only [hd, if_false]

/-- Each owned clause's predicate at one cycle of a stretch, reading the
stretch's `cfg` trace and the inputs; true for a cause the monitor does not
own. -/
private def clauseAt (c : ErrorCause) (cfg : Temporal.Trace M (List PortCfg))
    (X : Temporal.Trace M (CycleInput p)) (n : Fin M) : Bool :=
  match c with
  | .ptxRequest =>
      calendarRateOk p cfg (fun m => (X m).ptx_req_vld) (fun m => (X m).ptx_req_port) n
  | .ptxReqPort => slotPortOk p (cfg n) (X n).ptx_req_vld (X n).ptx_req_port.toNat
  | .prxCycle =>
      ((X n).prx_port.toNat < p.MAX_PORTS &&
        calendarRateOk p cfg (fun m => (X m).prx_vld) (fun m => (X m).prx_port) n)
  | .prxSlot => slotPortOk p (cfg n) (X n).prx_vld (X n).prx_port.toNat
  | .configChange => configStaticOk p cfg n
  | .portMap => portMapOk p (cfg n)
  | .ptxAnswer =>
      ptxAnswersOk p cfg (fun m => (X m).ptx_req_vld) (fun m => (X m).ptx_req_port)
        (fun m => (X m).ptx_vld) (fun m => (X m).ptx_port) n
  | .rxIntDrop =>
      noIntDropOk p (fun m => (X m).rxc_vld) (fun m => (X m).rxc_seg_vld)
        (fun m => (X m).rxc_eop) (fun m => (X m).rxc_err_cause) (fun m => (X m).stat_rx_vld)
        (fun m => (X m).stat_rx_cause) (fun m => (X m).stat_rxd_vld)
        (fun m => (X m).stat_rxd_n_lost) n
  | .rxcEmptyBeat => rxcVldOk p (X n).rxc_vld (X n).rxc_seg_vld
  | _ => true

/-- The verdict of cycle `n` of a stretch is the clause's predicate there. -/
private theorem stepOk_eq (X : Temporal.Trace M (CycleInput p)) (n : Fin M) (c : ErrorCause) :
    stepOk p ((impl p).stateBefore X n) (X n) (cfgOf p (X n)) c = clauseAt c (cfgT X) X n := by
  have hinv := inv_at X n
  cases c
  case ptxRequest => exact calendarRate_eq (cfgT X) _ _ hinv.req
  case prxCycle =>
    show (_ && _) = (_ && _)
    rw [show User.Impl.BoundaryMonitor.calendarRateNow p (cfgOf p (X n))
        ((X n).prx_vld, (X n).prx_port)
        ((impl p).stateBefore X n).prxHist = _ from calendarRate_eq (cfgT X) _ _ hinv.prx]
  case configChange =>
    show User.Impl.BoundaryMonitor.configStaticNow p _ _ = configStaticOk p _ _
    unfold User.Impl.BoundaryMonitor.configStaticNow configStaticOk prevAt?
    rw [hinv.prevCfg]
    rfl
  case ptxAnswer =>
    exact ptxAnswers_eq (cfgT X) _ _ (fun m => (X m).ptx_vld) (fun m => (X m).ptx_port) hinv.req
  all_goals rfl

private theorem mem_step_errors (st : (impl p).State) (x : CycleInput p) (c : ErrorCause) :
    c ∈ ((impl p).step st x).errors ↔ stepOk p st x (cfgOf p x) c = false := by
  change c ∈ stepErrors p st x (cfgOf p x) ↔ _
  unfold stepErrors
  rw [List.mem_filter, Bool.not_eq_true']
  refine ⟨And.right, fun h => ⟨?_, h⟩⟩
  cases c <;> first | (simp [stepCauses]; done) | exact Bool.noConfusion h

/-- One stretch avoids a cause exactly when its clause holds on every cycle. -/
private theorem not_reports_iff (X : Temporal.Trace M (CycleInput p)) (c : ErrorCause) :
    ¬(impl p).Reports X c ↔ ∀ n, clauseAt c (cfgT X) X n = true := by
  simp only [Vera.TestBench.Implementation.Reports, mem_step_errors, stepOk_eq]
  have hfin : c ∉ ((impl p).finish ((impl p).stateBefore X M)).errors := by
    simp [impl, User.Impl.BoundaryMonitor.implementation, User.Impl.BoundaryMonitor.finish]
  simp [hfin]


/-! ## Stretches -/

/-- Each owned cause's clauses, cycle by cycle on each stretch. -/
private theorem clauses_iff (s : Signals N p) (w w' : Wires N p) (e : Events N p)
    (st : State N p) (c : ErrorCause) :
    ClausesForCauseHold c p s w e st ↔
      ∀ epoch ∈ Temporal.Trace.epochs w.operationalActive, ∀ n,
        clauseAt c (w.cfg.slice epoch) ((cycles s w').slice epoch) n = true := by
  cases c <;> first | exact Iff.rfl | exact ⟨fun _ _ _ _ => rfl, fun _ => trivial⟩

private abbrev result (s : Signals N p) (w : Wires N p) :=
  Vera.TestBench.run (impl p) false w.operationalActive (cycles s w)

/-- On a stretch, the monitor's outputs are its steps'. -/
private theorem output_on {s : Signals N p} {w : Wires N p} {epoch : Temporal.Epoch N}
    (he : epoch ∈ Temporal.Trace.epochs w.operationalActive) (n : Fin epoch.length) :
    (result s w).output (epoch.get n) =
      ((impl p).step ((impl p).stateBefore ((cycles s w).slice epoch) n)
        ((cycles s w).slice epoch n)).output :=
  Vera.TestBench.run_output_on_epoch _ _ _ he n

private theorem cfg_slice {s : Signals N p} {w : Wires N p} {epoch : Temporal.Epoch N}
    (he : epoch ∈ Temporal.Trace.epochs w.operationalActive) :
    (Result.cfg (result s w)).slice epoch = cfgT ((cycles s w).slice epoch) := by
  funext n
  show ((result s w).output (epoch.get n)).cfg = _
  rw [output_on he]
  rfl

private theorem sound_main (s : Signals N p) (w : Wires N p) (e : Events N p) (st : State N p)
    (c : ErrorCause) (hno : c ∉ (result s w).errors) :
    ClausesForCauseHold c p s (withProducedWires w (result s w))
      (withProducedEvents e (result s w)) st := by
  rw [clauses_iff (w' := w)]
  rw [Vera.TestBench.not_mem_run_errors (impl p) _ c rfl] at hno
  intro epoch he n
  show clauseAt c ((Result.cfg (result s w)).slice epoch) _ n = true
  rw [cfg_slice (s := s) (w := w) he]
  exact (not_reports_iff _ c).mp (hno epoch he) n

private theorem complete_main (s : Signals N p) (w : Wires N p) (e : Events N p)
    (st : State N p) (c : ErrorCause)
    (hholds : ClausesForCauseHold c p s (withProducedWires w (result s w))
      (withProducedEvents e (result s w)) st) :
    c ∉ (result s w).errors := by
  rw [clauses_iff (w' := w)] at hholds
  rw [Vera.TestBench.not_mem_run_errors (impl p) _ c rfl]
  intro epoch he
  refine (not_reports_iff _ c).mpr fun n => ?_
  have h := hholds epoch he n
  rw [show (withProducedWires w (result s w)).cfg.slice epoch = _ from
    cfg_slice (s := s) (w := w) he] at h
  exact h


/-! ## Outputs -/

/-- `calendarOf` reads only the last MAX_PORTS cycles. -/
private theorem calendarOf_congr (cfg : List PortCfg) (n : Nat)
    {back back' : Nat → Option (BitVec portW)}
    (h : ∀ j < p.MAX_PORTS, back j = back' j) :
    calendarOf p cfg n back = calendarOf p cfg n back' := by
  have hw : (List.range p.MAX_PORTS).reverse.map back =
      (List.range p.MAX_PORTS).reverse.map back' :=
    List.map_congr_left fun j hj => h j (by simpa using hj)
  unfold calendarOf
  simp only [hw]

private theorem observe_main (s : Signals N p) (w : Wires N p) (e : Events N p)
    (st : State N p) :
    let r := result s w
    let w' := withProducedWires w r
    let e' := withProducedEvents e r
    designSpec.WireHolds .cfg s w' e' st ∧
      designSpec.EventHolds .txSop s w' e' st ∧
      designSpec.EventHolds .ptxStart s w' e' st ∧
      designSpec.EventHolds .prxStart s w' e' st ∧
      designSpec.EventHolds .rxcSop s w' e' st ∧
      designSpec.EventHolds .cfgMap s w' e' st ∧
      designSpec.EventHolds .calendar s w' e' st ∧
      designSpec.EventHolds .cfgChange s w' e' st ∧
      designSpec.EventHolds .bpChange s w' e' st ∧
      designSpec.EventHolds .statTxw s w' e' st ∧
      designSpec.EventHolds .statTxr s w' e' st ∧
      designSpec.EventHolds .statRxd s w' e' st ∧
      designSpec.EventHolds .errTxw s w' e' st ∧
      designSpec.EventHolds .errTxr s w' e' st ∧
      designSpec.EventHolds .errRx s w' e' st ∧
      designSpec.EventHolds .errCore s w' e' st := by
  intro r w' e'
  refine ⟨fun epoch he => cfg_slice (s := s) (w := w) he, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_,
    ?_, ?_, ?_, ?_, ?_⟩
  -- Events of one cycle's signals.
  case refine_1 => exact fun epoch he => funext fun n => congrArg (·.txSop) (output_on he n)
  case refine_2 => exact fun epoch he => funext fun n => congrArg (·.ptxStart) (output_on he n)
  case refine_3 => exact fun epoch he => funext fun n => congrArg (·.prxStart) (output_on he n)
  case refine_4 => exact fun epoch he => funext fun n => congrArg (·.rxcSop) (output_on he n)
  case refine_9 =>
    exact fun epoch he => funext fun j => funext fun n => congrArg (·.statTxw j) (output_on he n)
  case refine_10 =>
    exact fun epoch he => funext fun j => funext fun n => congrArg (·.statTxr j) (output_on he n)
  case refine_11 => exact fun epoch he => funext fun n => congrArg (·.statRxd) (output_on he n)
  case refine_12 => exact fun epoch he => funext fun n => congrArg (·.errTxw) (output_on he n)
  case refine_13 =>
    exact fun epoch he => funext fun j => funext fun n => congrArg (·.errTxr j) (output_on he n)
  case refine_14 =>
    exact fun epoch he => funext fun j => funext fun n => congrArg (·.errRx j) (output_on he n)
  case refine_15 => exact fun epoch he => funext fun n => congrArg (·.errCore) (output_on he n)
  case refine_5 =>
    intro epoch he
    funext n
    refine (congrArg (·.cfgMap) (output_on he n)).trans ?_
    show cfgMapOf p ((impl p).stateBefore ((cycles s w).slice epoch) n).prevCfg
        (cfgOf p ((cycles s w).slice epoch n)) =
      cfgMapOf p (prevAt? ((Result.cfg (result s w)).slice epoch) n)
        ((Result.cfg (result s w)).slice epoch n)
    rw [cfg_slice (s := s) (w := w) he, (inv_at _ n).prevCfg]
    rfl
  case refine_7 =>
    intro epoch he
    funext q n
    refine (congrArg (·.cfgChange q) (output_on he n)).trans ?_
    show cfgChangeOf ((impl p).stateBefore ((cycles s w).slice epoch) n).prevCfg
        (cfgOf p ((cycles s w).slice epoch n)) q.val =
      cfgChangeOf (prevAt? ((Result.cfg (result s w)).slice epoch) n)
        ((Result.cfg (result s w)).slice epoch n) q.val
    rw [cfg_slice (s := s) (w := w) he, (inv_at _ n).prevCfg]
    rfl
  case refine_8 =>
    intro epoch he
    funext q n
    refine (congrArg (·.bpChange q) (output_on he n)).trans ?_
    show bpChangeOf (cfgOf p ((cycles s w).slice epoch n))
        ((impl p).stateBefore ((cycles s w).slice epoch) n).prevBp
        ((cycles s w).slice epoch n).txc_bp q.val =
      bpChangeOf ((Result.cfg (result s w)).slice epoch n)
        (prevAt? (fun m => ((cycles s w).slice epoch m).txc_bp) n)
        ((cycles s w).slice epoch n).txc_bp q.val
    rw [cfg_slice (s := s) (w := w) he, (inv_at _ n).prevBp]
    rfl
  case refine_6 =>
    intro epoch he
    funext n
    refine (congrArg (·.calendar) (output_on he n)).trans ?_
    have hinv := inv_at ((cycles s w).slice epoch) n
    show calendarOf p (cfgOf p ((cycles s w).slice epoch n))
        ((impl p).stateBefore ((cycles s w).slice epoch) n).cycle
        (fun j => (sampleBack (prxT ((cycles s w).slice epoch) n)
          ((impl p).stateBefore ((cycles s w).slice epoch) n).prxHist j).map (·.2)) =
      calendarOf p ((Result.cfg (result s w)).slice epoch n) n.val
        (fun j => if j ≤ n.val then
          traceAt? (fun m => ((cycles s w).slice epoch m).prx_port) (n.val - j) else none)
    rw [cfg_slice (s := s) (w := w) he, hinv.cycle]
    apply calendarOf_congr
    intro j hj
    rw [sampleBack_eq _ hinv.prx (Nat.le_trans (Nat.le_of_lt hj) (Nat.le_max_left _ _))]
    by_cases hjn : j ≤ n.val
    · have hlt : n.val - j < epoch.length := by omega
      simp [hjn, traceAt?_lt _ hlt, prxT]
    · simp [hjn]


theorem correctness (p : Params) :
    Correctness (User.Impl.BoundaryMonitor.implementation p) where
  observe signals wires events state := observe_main signals wires events state
  sound signals wires events state cause := sound_main signals wires events state cause
  complete signals wires events state cause := complete_main signals wires events state cause

end mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.BoundaryMonitor
