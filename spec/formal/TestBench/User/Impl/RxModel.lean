import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.RxModel

/-!
# RX model

Runs in the operational domain. Each cycle it decodes the RX pins into the
`rxIn` wire, runs the spec's `rxStep` (D11 to D16) from the `rx` state, and
gives the `rxStep` wire, the `rxcSlot` event, the coverage events (`rxEnd`,
`prxCycle`, `rxcBeat`, `rxcEop`, `rxSopLatency`) and the next `rx` state. The
outputs are the spec's own functions applied to the cycle's values, so they are
the spec's wires and state by construction.

The state is the spec's `RxState` and the cycle index in the stretch (the
spec's `RxIn.cycle`). The runtime restarts the model from `init` at each
stretch, as the spec starts the `rx` state from `RxState.init` there. A
per-port count of the packets seen on IF-RXC is kept for messages only.

Per-cycle causes are decided from the cycle's `RxStep` (`stepOk`). The three
causes whose clauses are judged at the end of the trace (`rxIncomplete`,
`statRxIncomplete`, `errRxIncomplete`) are decided by `finish` from the final
`rx` state (`finalOk`); a stretch that deactivation ends judges none of them
(`cancel`).
-/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.RxModel

open Generated.Impl.RxModel

variable {p : Params}

structure State (_p : Params) where
  /-- The spec's `rx` state before this cycle. -/
  rx : RxState
  /-- The cycle's index in the operational stretch. -/
  cycle : Nat := 0
  /-- Packets seen on IF-RXC per port in the stretch (messages only). -/
  pkts : Array Nat := #[]

def idle (p : Params) : Produced p :=
  { rxIn := default
    rxStep := default
    rxcSlot := none
    rxEnd := fun _ => none
    prxCycle := none
    rxcBeat := none
    rxcEop := fun _ => none
    rxSopLatency := fun _ => none
    rx := (designSpec.state .rx).init p }

def init (p : Params) : State p :=
  { rx := RxState.init p, pkts := Array.replicate p.MAX_PORTS 0 }

/-! ## Wires and event (as `Wires.Field.definition` and
`Events.Field.definition`, on one cycle) -/

/-- The `rxIn` wire at the stretch's cycle `cycle`. -/
def rxInOf (p : Params) (x : CycleInput p) (cycle : Nat) : RxIn :=
  let (segs, contig) := rxSegsOf p x.rxc_seg_vld x.rxc_sop x.rxc_eop x.rxc_eop_err
    x.rxc_eop_bytes x.rxc_err_cause x.rxc_data
  let (stat, statOk) := rxStatOf p x.stat_rx_vld x.stat_rx_port x.stat_rx_drop x.stat_rx_len
    x.stat_rx_mc x.stat_rx_bc x.stat_rx_ctl x.stat_rx_cause x.stat_rx_oor x.stat_rxd_vld
    x.stat_rxd_port x.stat_rxd_n_runt x.stat_rxd_n_dis x.stat_rxd_n_lost
  let vld := x.rxc_vld
  let rxcEop := if vld then x.rxc_seg_vld &&& x.rxc_eop else 0
  let (errEvents, errCoreEvents, errOk) := rxErrOf p x.err_rx_vld x.err_rx_port x.err_rx_code
    x.err_core_vld x.err_core_port x.err_core_code
  { cycle
    err := namedLanes x.err_rx_vld x.err_rx_code (some ∘ errRxCodesOf)
    errCore := if x.err_core_vld then [some (errRxCodesOf x.err_core_code)] else [none]
    errEvents, errCoreEvents, errOk
    rxcCause := namedLanes rxcEop x.rxc_err_cause (some ∘ causesOf)
    statCause := namedLanes x.stat_rx_vld x.stat_rx_cause (some ∘ causesOf)
    slot := x.prx_port.toNat
    prx := if x.prx_vld then some (x.prx_port.toNat, columnsOf p x.prx_d x.prx_c) else none
    rxc := if vld then some (x.rxc_port.toNat, segs) else none
    rxcPort := x.rxc_port.toNat
    rxcContig := !vld || contig
    stat, statOk }

/-- The `rxcSlot` event. -/
def rxcSlotOf (r : RxStep) : Option RxcSlotDelay :=
  r.checks.slotDelay.map fun (q, d) => { port := q, cycles := d }

/-! ## Verdicts -/

/-- The causes decided per cycle. -/
def stepCauses : List ErrorCause :=
  [.prxGap, .prxRate, .rxEnableChange, .rxcBeat, .rxcPort, .rxcCalendar, .rxcLate, .rxPacket,
   .statRxEvent, .statRxMismatch, .errRxEvent, .errRxMismatch]

/-- Each per-cycle clause at this cycle, from the cycle's `rxStep`; true for
causes decided elsewhere. -/
def stepOk (r : RxStep) : ErrorCause → Bool
  | .prxGap => r.checks.prxGapOk
  | .prxRate => r.checks.rateOk
  | .rxEnableChange => r.checks.enableOk
  | .rxcBeat => r.checks.beatsOk
  | .rxcPort => r.checks.portOk
  | .rxcCalendar => r.checks.calendarOk
  | .rxcLate => r.checks.deliveryOk
  | .rxPacket => r.checks.pkts.all (fun k => k.expected == some k.observed)
  | .statRxEvent => r.checks.statOk
  | .statRxMismatch => r.checks.statMatch
  | .errRxEvent => r.checks.errOk
  | .errRxMismatch => r.checks.errMatch
  | _ => true

def stepErrors (r : RxStep) : List ErrorCause :=
  stepCauses.filter fun c => !stepOk r c

/-- The causes decided at the end of the trace. -/
def finalCauses : List ErrorCause := [.rxIncomplete, .statRxIncomplete, .errRxIncomplete]

/-- Each at-trace-end clause on the final `rx` state. -/
def finalOk (rx : RxState) : ErrorCause → Bool
  | .rxIncomplete => rx.ports.all (fun pt => pt.expect.isEmpty && pt.rxc.isNone)
  | .statRxIncomplete => rx.statsDone
  | .errRxIncomplete => rx.ports.all (·.errsDone)
  | _ => true

def finalErrors (rx : RxState) : List ErrorCause :=
  finalCauses.filter fun c => !finalOk rx c

/-! ## Messages

Messages only explain a verdict; they never decide one. They name coded values
by their mnemonics. -/

def shortName {α : Type} [Repr α] (a : α) : String := ((reprStr a).splitOn ".").getLast!

def causeName (c : ErrorCause) : String := shortName c

def namesTxt {α : Type} [Repr α] (l : List α) : String :=
  "[" ++ ", ".intercalate (l.map shortName) ++ "]"

def firstDiff (a b : Bytes) : Option Nat :=
  (List.range (max a.length b.length)).find? fun j => a[j]? != b[j]?

def byteAt (bs : Bytes) (j : Nat) : String :=
  match bs[j]? with
  | some b => hexByte b
  | none => "(end)"

def bytesDiffTxt (expected observed : Bytes) : String :=
  match firstDiff expected observed with
  | none => "same bytes"
  | some j =>
    s!"first difference at byte {j}: expected {byteAt expected j}, observed {byteAt observed j} " ++
      s!"(expected {expected.length} B, observed {observed.length} B)"

def statEvTxt (e : RxStatEv) : String :=
  s!"drop {e.drop.toNat} len {e.len} mc {e.mc.toNat} bc {e.bc.toNat} ctl {e.ctl.toNat} " ++
    s!"cause {namesTxt e.cause} oor {e.oor.toNat}"

def statExpTxt (e : RxStatExp) : String :=
  s!"drop {e.drop.toNat} len {e.len} mc {e.mc.toNat} bc {e.bc.toNat} ctl {e.ctl.toNat} " ++
    s!"cause {namesTxt e.cause} oor " ++ (match e.oor with | some o => toString o.toNat | none => "any")

def rxdTxt (r : RxdRec) : String := s!"n_runt {r.nRunt} n_dis {r.nDis} n_lost {r.nLost}"

def listTxt {α : Type} (f : α → String) (l : List α) : String := "[" ++ "; ".intercalate (l.map f) ++ "]"

/-- The states between the phases of `rxStep`, replayed for messages. -/
structure Phases where
  en : RxState
  /-- After the IF-PRX cycle, before and after the A5 bucket. -/
  prx : RxState
  frames : PrxFrames
  a5 : RxState
  /-- The state before the beat, with the cycle in the IF-PRX history. -/
  slot : RxState
  /-- After the beat's own checks (`beatPhase`), before the delays are judged. -/
  beat : RxState
  rxc : RxState
  stat : RxState

def phases (p : Params) (cfg : List PortCfg) (st : RxState) (i : RxIn) : Phases :=
  let en := rxEnablePhase p cfg st
  let (prx, frames) := prxPhase p cfg i.cycle en i.prx
  let (a5, _) := a5Phase p cfg i.cycle i.slot prx frames
  let slot := slotPhase p cfg (invalidPhase p a5 i) i.cycle i.slot
  let (beat, _) := beatPhase p cfg i.cycle slot i.rxc i.rxcContig
  let (rxc, _) := rxcPhase p cfg i.cycle slot i.rxc i.rxcPort i.rxcContig
  { en, prx, frames, a5, slot, beat, rxc, stat := (rxStatPhase p rxc i.stat).1 }

def beatDetail (p : Params) (st : RxState) (i : RxIn) : String :=
  match i.rxc with
  | none => ""
  | some (q, segs) =>
    if p.MAX_PORTS ≤ q then s!"rxc_port {q} out of 0..{p.MAX_PORTS - 1}" else
    let (cur, structure_) := segs.foldl
      (fun (acc : Option Nat × List String) s =>
        let (cur, errs) := acc
        let errs := if s.eop && s.err != !s.cause.isEmpty then
            errs ++ [s!"rxc_eop_err {if s.err then 1 else 0} with causes {namesTxt s.cause}"]
          else errs
        match cur with
        | none =>
          if s.sop then (if s.eop then none else some s.bytes.length, errs)
          else (none, errs ++ ["a segment outside a packet"])
        | some n =>
          if s.sop then (if s.eop then none else some s.bytes.length, errs ++ ["a SOP segment inside a packet"])
          else (if s.eop then none else some (n + s.bytes.length), errs))
      ((st.ports.getD q {}).rxc.map (·.length), [])
    let parts : List String :=
      (if i.rxcContig then [] else ["valid segments not contiguous from the first wire segment"]) ++
      (if segs.countP (·.sop) ≤ 2 then [] else [s!"{segs.countP (·.sop)} SOP segments (at most 2)"]) ++
      (if segs.countP (·.eop) ≤ 2 then [] else [s!"{segs.countP (·.eop)} EOP segments (at most 2)"]) ++
      structure_ ++
      (match cur with
       | some n => if 64 ≤ n then [] else [s!"a packet open at the end of the beat has {n} B (under 64)"]
       | none => [])
    s!"IF-RXC beat for port {q} breaks D16 / REQ-TOP-010: " ++ "; ".intercalate parts

def delaysTxt (ds : List Nat) : String := "{" ++ ",".intercalate (ds.map toString) ++ "}"

/-- The IF-PRX cycle a delay pairs the cycle with, as text. -/
def slotTxt (s : Option RxSlot) : String :=
  match s with
  | some s => s!"IF-PRX cycle {s.cycle} (prx_port {s.port}, its slot {s.idx})"
  | none => "no IF-PRX cycle (before the stretch)"

/-- rxcPort: the delays alive before the cycle, and the port each pairs with. -/
def portDetail (ph : Phases) (i : RxIn) : String :=
  let ds := ph.slot.cands
  s!"rxc_port {i.rxcPort} in cycle {i.cycle} is prx_port delayed by none of the RX pipeline delays " ++
    s!"still alive {delaysTxt ds}: " ++
    ", ".intercalate (ds.map fun d =>
      s!"D={d} pairs with " ++ slotTxt ph.slot.hist[d]?) ++
    " (rxc_port follows prx_port by one constant delay every cycle, D16, REQ-TOP-015)"

/-- rxcCalendar: the delays that passed rxc_port, and why each fails the beat. -/
def calendarDetail (p : Params) (cfg : List PortCfg) (ph : Phases) (i : RxIn) : String :=
  match i.rxc with
  | none => ""
  | some (q, segs) =>
    let ds := ph.slot.cands.filter fun d => delayPortOk ph.slot.hist[d]? i.rxcPort
    let sent := (ph.beat.ports.getD q {}).sent
    s!"IF-RXC beat for port {q} with {segs.length} valid segment(s), {sent} B sent by the port in all; " ++
      s!"no RX pipeline delay that explains rxc_port {delaysTxt ds} explains it: " ++
      "; ".intercalate (ds.map fun d =>
        match ph.slot.hist[d]? with
        | none => s!"D={d}: no IF-PRX cycle {d} cycles back to pair with"
        | some s => s!"D={d}: {slotTxt (some s)}: only {s.avail} B received by then") ++
      (if p.MAX_PORTS ≤ q || (cfgAt cfg q).rst then " (port out of range or in reset)" else "")

/-- rxcLate: the delays that passed rxc_port and the beat, and each one's
missing segment. -/
def lateDetail (p : Params) (cfg : List PortCfg) (ph : Phases) (i : RxIn) : String :=
  let ds := (ph.slot.cands.filter fun d => delayPortOk ph.slot.hist[d]? i.rxcPort).filter fun d =>
    delayBeatOk p cfg ph.beat ph.slot.hist[d]? i.rxc
  s!"no RX pipeline delay that explains rxc_port and the beats {delaysTxt ds} meets REQ-TOP-018: " ++
    "; ".intercalate (ds.filterMap fun d =>
      ph.slot.hist[d]?.map fun s =>
        let pt := ph.beat.ports.getD s.port {}
        let due := firstDue p (cfgAt cfg s.port) pt
        let done := (pt.rxc.map (·.length)).getD 0
        s!"D={d}: after port {s.port}'s beat for its slot {s.idx} ({slotTxt (some s)}), its next " ++
          s!"segment (after {done} B of the packet on IF-RXC) is not out, due by its slot " ++
          s!"{(due.map toString).getD "?"}") ++
    " (the second of the port's slots after the IF-PRX cycle holding the segment's last byte, " ++
    "REQ-TOP-018 RX delivery)"

def rateDetail (p : Params) (cfg : List PortCfg) (ph : Phases) (i : RxIn) : String :=
  let q := i.slot
  let c := cfgAt cfg q
  let pt0 := ph.prx.ports.getD q {}
  let (_, peak) := a5Slot p pt0.nslots pt0 ph.frames
  let peakTxt := match peak with | some x => toString x | none => "?"
  s!"port {q} ({2 ^ c.speed} x 200G): a frame ending in its slot {pt0.nslots} (cycle {i.cycle}) " ++
    s!"makes the frames of a window of its slots exceed the line rate by {peakTxt} B, over " ++
    s!"G x 8 x OUT_N = {a5Depth p c} B (G = {amGap c.speed}); each frame counts 8 + L + 12 B, each " ++
    s!"slot of the window {wordBytes * p.OUT_N} B, windows holding their frames whole (A5)"

def statDetail (p : Params) (x : CycleInput p) : String :=
  let rx := (List.range statRxLanes).filterMap fun j =>
    if !x.stat_rx_vld.getLsbD j then none else
    let q := (lane x.stat_rx_port j).toNat
    if q < p.MAX_PORTS then none else some s!"stat_rx lane {j}: port {q} out of range"
  let bound := p.OUT_N / 2
  let rxd : List String :=
    if !x.stat_rxd_vld then [] else
    (if x.stat_rxd_port.toNat < p.MAX_PORTS then [] else
      [s!"stat_rxd port {x.stat_rxd_port.toNat} out of range"]) ++
    ([("stat_rxd_n_runt", x.stat_rxd_n_runt), ("stat_rxd_n_dis", x.stat_rxd_n_dis),
      ("stat_rxd_n_lost", x.stat_rxd_n_lost)].filterMap fun (name, v) =>
      if v.toNat ≤ bound then none else some s!"{name} {v.toNat} over OUT_N / 2 = {bound}")
  "STAT-RX / STAT-RXD record(s) with a bad port or count: " ++ "; ".intercalate (rx ++ rxd)

def errEventDetail (p : Params) (x : CycleInput p) : String :=
  let ev := (List.range errRxLanes).filterMap fun j =>
    if x.err_rx_vld.getLsbD j then
      some ((lane x.err_rx_port j).toNat, errRxCodesOf (lane x.err_rx_code j))
    else none
  let core := if x.err_core_vld then [(x.err_core_port.toNat, errRxCodesOf x.err_core_code)] else []
  let parts : List String :=
    ((ev ++ core).filterMap fun (q, cs) =>
      if q < p.MAX_PORTS then none else some s!"event {namesTxt cs} names port {q}, out of range") ++
    (ev.filterMap fun (q, cs) =>
      let bad := cs.filter (ErrRxCode.RX_RUNT.bit < ·.bit)
      if bad.isEmpty then none
      else some s!"rx_unpack event for port {q} carries mac_core code(s) {namesTxt bad}") ++
    (core.filterMap fun (q, cs) =>
      let bad := cs.filter (·.bit < ErrRxCode.RX_RUNT.bit)
      if bad.isEmpty then none
      else some s!"mac_core event for port {q} carries cause code(s) {namesTxt bad}")
  "illegal ERR-RX event(s): " ++ "; ".intercalate parts

def errMatchDetail (p : Params) (st : RxState) (i : RxIn) : String :=
  let firstBad := fun (q : Nat) (lane : String) (exp : List (List ErrRxCode)) (obs : List (List ErrRxCode)) =>
    let pairs := exp.zip obs
    match pairs.find? (fun (e, o) => e != o) with
    | some (e, o) =>
      [s!"port {q}: {lane} ERR-RX event {namesTxt o}, but the next one expected is {namesTxt e}"]
    | none => []
  let parts := (List.range p.MAX_PORTS).flatMap fun q =>
    let pt := st.ports.getD q {}
    if pt.hadReset then [] else
    let e := pt.err
    firstBad q "rx_unpack" e.exp (e.obs ++ (i.errEvents.filter (·.1 == q)).map (·.2)) ++
      firstBad q "mac_core" e.coreExp (e.coreObs ++ (i.errCoreEvents.filter (·.1 == q)).map (·.2))
  "ERR-RX events disagree with the model: " ++ "; ".intercalate parts

/-- The first STAT-RX event of each port, and the first STAT-RXD record, that
disagree with the model's (`rxStatPhase`), from the state before the phase. -/
def statMatchDetail (p : Params) (st : RxState) (i : RxIn) : String :=
  let parts := (List.range p.MAX_PORTS).flatMap fun q =>
    let pt := st.ports.getD q {}
    if pt.hadReset then [] else
    let ev := i.stat.filter (·.port == q)
    let obs := pt.stat.obs ++ ev.filterMap (·.rx)
    match (pt.stat.exp.zip obs).find? (fun (e, o) => !e.agrees o) with
    | some (e, o) => [s!"port {q}: STAT-RX event {statEvTxt o}, but the model's next is {statExpTxt e}"]
    | none => []
  let reset := fun (q : Nat) => (st.ports.getD q {}).hadReset
  let rxdObs := (st.rxdObs ++ i.stat.filterMap fun e => e.rxd.map (e.port, ·)).filter (!reset ·.1)
  let rxdBad := match ((st.rxdExp.filter (!reset ·.1)).zip rxdObs).find? (fun (e, o) => e != o) with
    | some ((qe, e), (qo, o)) =>
      [s!"STAT-RXD record port {qo} {rxdTxt o}, but the model's next, in IF-PRX cycle order over all " ++
        s!"ports, is port {qe} {rxdTxt e}"]
    | none => []
  "STAT-RX events disagree with the model: " ++ "; ".intercalate (parts ++ rxdBad)

def pktOrdinal (pkts : Array Nat) (ks : List RxcPkt) (j : Nat) : Nat :=
  let k := ks.getD j {}
  pkts.getD k.port 0 + ((ks.take j).filter (·.port == k.port)).length + 1

/-- One message per failing cause. -/
def stepMessage (p : Params) (st : State p) (x : CycleInput p) (i : RxIn) (r : RxStep)
    (c : ErrorCause) : String :=
  let cfg := x.cfg
  let ph := phases p cfg st.rx i
  let ks := r.checks.pkts
  let detail : String := match c with
    | .prxGap =>
        let pt := ph.en.ports.getD i.slot {}
        s!"invalid IF-PRX cycle (prx_vld = 0) for port {i.slot} inside a frame " ++
          s!"({pt.dec.bytesRev.length} B received since its /S/ at cycle {pt.dec.sCycle})"
    | .rxEnableChange =>
        let ports := (List.range p.MAX_PORTS).filter fun q =>
          let c := cfgAt cfg q
          let a := st.rx.ports.getD q {}
          let b := ph.rxc.ports.getD q {}
          !(c.rst || a.enPrev == c.enRx ||
            (if c.enRx then !a.dec.inFrame else !b.dec.inFrame && b.expect.isEmpty && b.rxc.isNone))
        "; ".intercalate (ports.map fun q =>
          let a := st.rx.ports.getD q {}
          let b := ph.rxc.ports.getD q {}
          if (cfgAt cfg q).enRx then
            s!"cfg_port_en_rx[{q}] set during a frame of the port on IF-PRX (A8): " ++
              s!"{a.dec.bytesRev.length} B received since its /S/ at cycle {a.dec.sCycle}"
          else
            let parts : List String :=
              (if b.dec.inFrame then
                [s!"a frame of the port is in progress on IF-PRX ({b.dec.bytesRev.length} B since " ++
                  s!"its /S/ at cycle {b.dec.sCycle})"] else []) ++
              (if b.expect.isEmpty then [] else
                [s!"{b.expect.length} delivered packet(s) not yet on IF-RXC"]) ++
              (match b.rxc with
               | some bs => [s!"a packet open on IF-RXC ({bs.length} B so far)"]
               | none => [])
            s!"cfg_port_en_rx[{q}] cleared before the port drained (A8): " ++ "; ".intercalate parts)
    | .prxRate => rateDetail p cfg ph i
    | .rxcBeat => beatDetail p ph.slot i
    | .rxcPort => portDetail ph i
    | .rxcCalendar => calendarDetail p cfg ph i
    | .rxcLate => lateDetail p cfg ph i
    | .rxPacket =>
        "; ".intercalate (((List.range ks.length).filter fun j =>
            let k := ks.getD j {}
            k.expected != some k.observed).map fun j =>
          let k := ks.getD j {}
          let head := s!"packet #{pktOrdinal st.pkts ks j} on port {k.port} ({k.observed.bytes.length} B)"
          match k.expected with
          | none => s!"{head}: the port has no delivered frame for it"
          | some e =>
            if e.bytes != k.observed.bytes then s!"{head}: {bytesDiffTxt e.bytes k.observed.bytes}"
            else s!"{head}: causes {namesTxt k.observed.cause}, expected {namesTxt e.cause}")
    | .statRxEvent => statDetail p x
    | .statRxMismatch => statMatchDetail p ph.rxc i
    | .errRxEvent => errEventDetail p x
    | .errRxMismatch => errMatchDetail p ph.stat i
    | _ => ""
  s!"cycle {i.cycle}: {causeName c}: {detail}"

def finalMessage (p : Params) (rx : RxState) (c : ErrorCause) : String :=
  let ports := (List.range p.MAX_PORTS).filterMap fun q => (rx.ports[q]?).map (q, ·)
  let detail : List String := match c with
    | .rxIncomplete =>
        ports.filterMap fun (q, pt) =>
          if pt.expect.isEmpty && pt.rxc.isNone then none else
          some (s!"port {q}: " ++
            (if pt.expect.isEmpty then "" else
              s!"{pt.expect.length} delivered frame(s) never seen on IF-RXC (the first of " ++
                s!"{(pt.expect.head?.map (·.bytes.length)).getD 0} B, /S/ at cycle " ++
                s!"{(pt.expectAt.head?).getD 0})") ++
            (match pt.rxc with
             | some bs => s!"{if pt.expect.isEmpty then "" else ", "}a packet unfinished on IF-RXC ({bs.length} B so far)"
             | none => ""))
    | .statRxIncomplete =>
        let reset := fun (q : Nat) => (rx.ports.getD q {}).hadReset
        let rxdExp := rx.rxdExp.filter (!reset ·.1)
        let rxdObs := rx.rxdObs.filter (!reset ·.1)
        let rxdTxt' := fun (r : Nat × RxdRec) => s!"port {r.1} {rxdTxt r.2}"
        (ports.filterMap fun (q, pt) =>
          if pt.statsDone then none else
          let s := pt.stat
          let parts : List String :=
            (if s.exp.isEmpty then [] else [s!"STAT-RX event(s) missing: {listTxt statExpTxt s.exp}"]) ++
            (if s.obs.isEmpty then [] else [s!"STAT-RX event(s) extra: {listTxt statEvTxt s.obs}"])
          some s!"port {q}: {"; ".intercalate parts}") ++
        (if rxdExp.isEmpty then [] else [s!"STAT-RXD record(s) missing: {listTxt rxdTxt' rxdExp}"]) ++
        (if rxdObs.isEmpty then [] else [s!"STAT-RXD record(s) extra: {listTxt rxdTxt' rxdObs}"])
    | .errRxIncomplete =>
        ports.filterMap fun (q, pt) =>
          if pt.errsDone then none else
          let e := pt.err
          let parts : List String :=
            (if e.exp.isEmpty then [] else
              [s!"rx_unpack event(s) missing: {", ".intercalate (e.exp.map namesTxt)}"]) ++
            (if e.obs.isEmpty then [] else
              [s!"rx_unpack event(s) extra: {", ".intercalate (e.obs.map namesTxt)}"]) ++
            (if e.coreExp.isEmpty then [] else
              [s!"mac_core event(s) missing: {", ".intercalate (e.coreExp.map namesTxt)}"]) ++
            (if e.coreObs.isEmpty then [] else
              [s!"mac_core event(s) extra: {", ".intercalate (e.coreObs.map namesTxt)}"])
          some s!"port {q}: {"; ".intercalate parts}"
    | _ => []
  s!"end of trace: {causeName c}: {"; ".intercalate detail}"

/-! ## Step -/

def step (p : Params) (state : State p) (input : CycleInput p) :
    Vera.TestBench.StepResult (State p) (Produced p) ErrorCause :=
  let i := rxInOf p input state.cycle
  let r := formal.rxStep p input.cfg state.rx i
  let errors := stepErrors r
  { state := { rx := r.next
               cycle := state.cycle + 1
               pkts := r.checks.pkts.foldl (fun a k => a.modify k.port (· + 1)) state.pkts }
    output := { rxIn := i
                rxStep := r
                rxcSlot := rxcSlotOf r
                rxEnd := fun j => r.checks.ends[j.val]?
                prxCycle := r.checks.prxCov
                rxcBeat := rxcBeatCov p input.cfg i r
                rxcEop := fun j => (rxcEopCovs p i)[j.val]?
                rxSopLatency := fun j => (rxSopLatencyCovs r)[j.val]?
                rx := r.next }
    errors
    messages := errors.map (stepMessage p state input i r) }

/-- The end of the trace: the at-trace-end clauses on the final state. -/
def finish (p : Params) (state : State p) :
    Vera.TestBench.FinishResult ErrorCause :=
  let errors := finalErrors state.rx
  { errors
    messages := errors.map (finalMessage p state.rx) }

/-- A stretch that deactivation ends: the at-trace-end clauses are not judged
on it, and every other clause was judged cycle by cycle. -/
def cancel (_p : Params) (_state : State _p) :
    Vera.TestBench.FinishResult ErrorCause :=
  { errors := [] }

def implementation (p : Params) : Implementation p where
  State := State p
  init := init p
  idle := idle p
  step := step p
  finish := finish p
  cancel := cancel p

end mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.RxModel
