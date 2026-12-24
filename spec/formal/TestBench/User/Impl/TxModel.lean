import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.TxModel

/-!
# TX model

Runs in the operational domain. Each cycle it decodes the TX pins into the
`txIn` wire, runs the spec's `txStep` (D1 to D10) from the `tx` state, and
gives the `txStep` wire, the `ptxSlot` event, the coverage events (`txBeat`,
`txEop`, `txFrame`, `txStart`, `ptxSkip`, `ptxAnswer`) and the next `tx` state. The
outputs are the spec's own functions applied to the cycle's values, so they are
the spec's wires and state by construction.

The state is the spec's `TxState` and the cycle index in the stretch (the
spec's `TxIn.cycle`, which counts from the start of the operational stretch).
The runtime restarts the model from `init` at each stretch, as the spec starts
the `tx` state from `TxState.init` there. A per-port count of the frames seen
on IF-PTX is kept for messages only.

Per-cycle causes are decided from the cycle's `TxIn` and `TxStep` verdicts
(`stepOk`); the three causes whose clauses are judged at the end of the trace
(`txIncomplete`, `statTxIncomplete`, `errTxIncomplete`) are decided by `finish` from
the final `tx` state (`finalOk`). A stretch that deactivation ends judges none
of them (`cancel`), as the spec's `atTraceEnd` flag says.
-/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.TxModel

open Generated.Impl.TxModel

variable {p : Params}

structure State (_p : Params) where
  /-- The spec's `tx` state before this cycle. -/
  tx : TxState
  /-- The cycle's index in the operational stretch. -/
  cycle : Nat := 0
  /-- Frames seen on IF-PTX per port in the stretch (messages only). -/
  frames : Array Nat := #[]
  /-- ptx_req_vld and ptx_req_port of the previous cycles of the stretch, most
  recent first, at most `reqHistLen` of them (the `ptxSkip` event). -/
  reqHist : List (Bool × BitVec portW) := []

/-- Past requests kept: the `ptxSkip` event reads PCS_RTN_DLY and
PCS_RTN_DLY + MAX_PORTS cycles back. -/
def reqHistLen (p : Params) : Nat := p.PCS_RTN_DLY + p.MAX_PORTS

def idle (p : Params) : Produced p :=
  { txIn := default
    txStep := default
    ptxSlot := none
    txBeat := none
    txEop := fun _ => none
    txFrame := fun _ => none
    txStart := fun _ => none
    ptxSkip := none
    ptxAnswer := none
    tx := (designSpec.state .tx).init p }

def init (p : Params) : State p :=
  { tx := TxState.init p, frames := Array.replicate p.MAX_PORTS 0 }

/-! ## Wires and event (as `Wires.Field.definition` and
`Events.Field.definition`, on one cycle) -/

/-- The `txIn` wire at the stretch's cycle `cycle`. -/
def txInOf (p : Params) (x : CycleInput p) (cycle : Nat) : TxIn :=
  let (stat, statOk) := txStatOf p x.stat_txw_vld x.stat_txw_port x.stat_txw_kind x.stat_txw_len
    x.stat_txw_mc x.stat_txw_bc x.stat_txr_vld x.stat_txr_port x.stat_txr_kind x.stat_txr_len
    x.stat_txr_mc x.stat_txr_bc
  let txcEop := if x.txc_vld then x.txc_seg_vld &&& x.txc_eop else 0
  let (errwEvents, errrEvents, errOk) := txErrOf p x.err_txw_vld x.err_txw_port x.err_txw_code
    x.err_txr_vld x.err_txr_port x.err_txr_code x.err_txr_addr
  { cycle
    errw := if x.err_txw_vld then [some (errTxCodesOf x.err_txw_code)] else [none]
    errr := namedLanes x.err_txr_vld x.err_txr_code (some ∘ errTxCodesOf)
    errwEvents, errrEvents, errOk
    fcsCtrl := namedLanes txcEop x.txc_fcs_ctrl (some ∘ FcsCtrl.ofCode)
    txwKind := namedLanes x.stat_txw_vld x.stat_txw_kind TxWrKind.ofCode?
    txrKind := namedLanes x.stat_txr_vld x.stat_txr_kind TxRdKind.ofCode?
    beat :=
      if x.txc_vld then
        some (beatOf p x.txc_port x.txc_seg_vld x.txc_sop x.txc_eop x.txc_eop_bytes
          x.txc_fcs_ctrl x.txc_data)
      else none
    writes := ramWrites p x.ram_we x.ram_waddr x.ram_wdata
    reads := ramReads p x.ram_re x.ram_raddr
    rdata := x.ram_rdata.toList
    ruerr := (List.range p.IN_W).map x.ram_uerr.getLsbD
    answer :=
      if x.ptx_vld then some (x.ptx_port.toNat, columnsOf p x.ptx_d x.ptx_c) else none
    bp := (List.range p.MAX_PORTS).map x.txc_bp.getLsbD
    stat, statOk }

/-- The `ptxSlot` event. -/
def ptxSlotOf (i : TxIn) (r : TxStep) : Option PtxSlotUse :=
  i.answer.map fun (q, _) => { port := q, starts := r.checks.starts, extraIdle := r.checks.extraIdle }

/-- `reqBack` on the kept history: the request j cycles back (j = 0 this
cycle), if the stretch has that cycle. -/
def reqBackNow (cur : Bool × BitVec portW) (hist : List (Bool × BitVec portW)) (j : Nat) :
    Option (Bool × BitVec portW) :=
  if j = 0 then some cur else hist[j - 1]?

/-- The `ptxSkip` event. -/
def ptxSkipNow (p : Params) (st : State p) (x : CycleInput p) : Option PtxSkipCov :=
  let back := reqBackNow (x.ptx_req_vld, x.ptx_req_port) st.reqHist
  ptxSkipOf p x.cfg st.cycle st.tx (back p.PCS_RTN_DLY) (back (p.PCS_RTN_DLY + p.MAX_PORTS))

/-! ## Verdicts -/

/-- The causes decided per cycle. -/
def stepCauses : List ErrorCause :=
  [.clientBeat, .clientOverflow, .ramReturn, .txEnableChange, .ramWrite, .txOverflow, .ramRead,
   .ramReadPort,
   .ptxEncoding, .ptxGap, .ptxStart, .ptxFrame, .ptxFrameLength, .ptxUnderrun, .statTxEvent,
   .statTxMismatch, .errTxEvent, .errTxMismatch]

/-- Each per-cycle clause at this cycle, from the cycle's `txIn` and `txStep`;
true for causes decided elsewhere. -/
def stepOk (p : Params) (i : TxIn) (r : TxStep) : ErrorCause → Bool
  | .clientBeat => i.beat.all (·.a1Ok p)
  | .clientOverflow => r.checks.a2Ok
  | .ramReturn => r.checks.ramAsWritten
  | .txEnableChange => r.checks.enableOk
  | .ramWrite => r.checks.writeOk
  | .txOverflow => r.checks.overflowOk
  | .ramRead => r.checks.readOk
  | .ramReadPort => r.checks.readOnePort
  | .ptxEncoding => r.checks.encodingOk
  | .ptxGap => r.checks.gapOk
  | .ptxStart => r.checks.startOk
  | .ptxFrame => r.checks.frames.all (fun f => f.expected == some f.observed)
  | .ptxFrameLength => r.checks.frames.all (·.lenOk)
  | .ptxUnderrun => r.checks.frames.all (·.underrunOk) && r.checks.behindOk
  | .statTxEvent => r.checks.statOk
  | .statTxMismatch => r.checks.statMatch
  | .errTxEvent => r.checks.errOk
  | .errTxMismatch => r.checks.errMatch
  | _ => true

def stepErrors (p : Params) (i : TxIn) (r : TxStep) : List ErrorCause :=
  stepCauses.filter fun c => !stepOk p i r c

/-- The causes decided at the end of the trace. -/
def finalCauses : List ErrorCause := [.txIncomplete, .statTxIncomplete, .errTxIncomplete]

/-- Each at-trace-end clause on the final `tx` state. -/
def finalOk (tx : TxState) : ErrorCause → Bool
  | .txIncomplete => tx.ports.all (fun pt => pt.pkts.all (·.frameDone) && !pt.dec.inFrame)
  | .statTxIncomplete => tx.ports.all (·.statsDone)
  | .errTxIncomplete => tx.ports.all (·.errsDone)
  | _ => true

def finalErrors (tx : TxState) : List ErrorCause :=
  finalCauses.filter fun c => !finalOk tx c

/-! ## Messages

Messages only explain a verdict; they never decide one. They name coded values
by their mnemonics and PCS lanes as `0xFD (/T/)`. -/

def shortName {α : Type} [Repr α] (a : α) : String := ((reprStr a).splitOn ".").getLast!

def causeName (c : ErrorCause) : String := shortName c

def namesTxt {α : Type} [Repr α] (l : List α) : String :=
  "[" ++ ", ".intercalate (l.map shortName) ++ "]"

def hexN (digits : Nat) (v : Nat) : String :=
  let d := (Nat.toDigits 16 v).map Char.toUpper
  "0x" ++ String.ofList (List.replicate (digits - d.length) '0' ++ d)

def hex64 (w : BitVec 64) : String := hexN 16 w.toNat

def laneTxt (l : Lane) : String := s!"{hexByte l.byte} ({l.mnemonic})"

def columnTxt (col : Column) : String := "[" ++ ", ".intercalate (col.map laneTxt) ++ "]"

/-- The first offset where two byte strings differ, if they do. -/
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

def optTxt {α : Type} [ToString α] (o : Option α) : String :=
  match o with
  | some v => toString v
  | none => "any"

def wrExpTxt (e : TxWrExp) : String :=
  s!"{shortName e.kind} len {optTxt e.len}" ++
    (match e.da with
     | some (mc, bc) => s!" mc {mc.toNat} bc {bc.toNat}"
     | none => "")

def wrEvTxt (e : TxWrEv) : String := s!"{shortName e.kind} len {e.len} mc {e.mc.toNat} bc {e.bc.toNat}"

def rdEvTxt (e : TxRdEv) : String := s!"{shortName e.kind} len {e.len} mc {e.mc.toNat} bc {e.bc.toNat}"

def listTxt {α : Type} (f : α → String) (l : List α) : String := "[" ++ "; ".intercalate (l.map f) ++ "]"

/-- The states between the phases of `txStep`, replayed for messages. -/
structure Phases where
  ret : TxState
  ans : TxState
  rd : TxState
  wr : TxState
  stat : TxState
  err : TxState
  behind : TxState
  port : TxState

def phases (p : Params) (cfg : List PortCfg) (st : TxState) (i : TxIn) : Phases :=
  let (ret, _) := returnPhase p i.cycle st i.rdata i.ruerr
  let (ans, _) := answerPhase p cfg i.cycle ret i.answer
  let (rd, _) := readPhase p cfg i.cycle ans i.reads
  let (wr, _, _) := writePhase p cfg i.cycle st rd i.writes
  let (stat, _) := txStatPhase p wr i.stat
  let (err, _) := txErrPhase p stat i.errwEvents i.errrEvents
  let (behind, _) := behindPhase p cfg i.cycle err i.bp
  let (port, _) := txPortPhase p cfg behind i.beat
  { ret, ans, rd, wr, stat, err, behind, port }

/-- The answer's columns replayed through `ptxColumn`: the first column whose
verdict `bad` turns, with the port's decoder before it. -/
def firstBadColumn (p : Params) (cfg : List PortCfg) (cycle : Nat) (st : TxState)
    (answer : Option (Nat × List Column)) (bad : TxChecks → Bool) :
    Option (Nat × Nat × Column × PtxDec × TxPort) :=
  match answer with
  | none => none
  | some (q, cols) =>
    let c := cfgAt cfg q
    if p.MAX_PORTS ≤ q || c.rst then none else
    let (_, _, found) := cols.foldl
      (fun (acc : (TxPort × TxChecks) × Nat × Option (Nat × Nat × Column × PtxDec × TxPort)) col =>
        let (s, j, found) := acc
        let s' := ptxColumn p c cycle q s col
        let found := if found.isNone && bad s'.2 then some (q, j, col, s.1.dec, s.1) else found
        (s', j + 1, found))
      (((st.ports.getD q {}), ({} : TxChecks)), 0, none)
    found

def a1Detail (p : Params) (b : Beat) : String :=
  let rev := b.segs.reverse
  let tail := rev.takeWhile (!·.sop) ++ (rev.dropWhile (!·.sop)).take 1
  let packets := b.segs.countP (·.sop) + (if b.segs.head?.any (!·.sop) then 1 else 0)
  let reserved := (List.range b.segs.length).filter fun j =>
    (b.segs[j]?).any fun s => s.eop && s.fcs == .RESERVED
  let parts : List String :=
    (if b.port < p.MAX_PORTS then [] else [s!"txc_port {b.port} out of 0..{p.MAX_PORTS - 1}"]) ++
    (if reserved.isEmpty then [] else
      [s!"txc_fcs_ctrl RESERVED on EOP segment(s) {reserved} (wire order)"]) ++
    (if packets ≤ 2 then [] else [s!"segments of {packets} packets (at most 2)"]) ++
    (if !rev.any (·.sop) || tail.any (·.eop) || 64 ≤ (tail.map (·.bytes.length)).sum then [] else
      [s!"a packet that starts in the beat and stays open has {(tail.map (·.bytes.length)).sum} B (under 64)"])
  s!"IF-TXC beat for port {b.port} breaks A1: " ++ "; ".intercalate parts

/-- REQ-PCK-007 (spec <req-pck-007>): why the overflow verdict of a port's head
beat fails, from its fit by the occupancy entering the cycle and the writes
seen (`portWrites`). -/
def overflowWhy (p : Params) (c : PortCfg) (freedIn : Nat) (pt : TxPort) (pd : Pending)
    (ws : List (Nat × Nat × BitVec 64)) : String :=
  let e := beatWrites p c pt (d3Beat pt pd).pieces
  let o := overflowWrites p c pt pd
  let fitsNow := beatFits p c freedIn pt e.length
  let fitFirst := pd.fitAtHead.getD fitsNow
  let occ := pt.w - freedIn
  let sum := s!"occupancy {occ} + {e.length} word(s) + SEG_W {p.SEG_W} vs {c.regionWords p} region words"
  let headroom := !o.isEmpty && (takeWrites o ws).isSome
  let whole := (takeWrites e ws).isSome
  let fact :=
    if !fitsNow && whole && !headroom then
      "it does not fit, so it is the overflow beat, but it was written whole"
    else if fitsNow && headroom then
      "it fits, but only its first segment was written into the headroom (the overflow form): a beat that fits was dropped"
    else if o.isEmpty && fitFirst then
      "it fits (it did when it first waited for its writes), but a later beat's writes came first: a beat that fits was dropped"
    else if !o.isEmpty then
      s!"a packet is open, yet neither the beat ({e.length} word(s)) nor its headroom write ({o.length} word(s)) came before a later beat's writes"
    else "its writes do not follow REQ-PCK-007"
  s!"the beat of cycle {pd.beatAt} ({sum}): {fact} (REQ-PCK-007: the overflow beat is the first " ++
    "whose words do not fit, by the occupancy at the cycle its words are written; no beat that fits is dropped)"

/-- The writes' or the overflow verdict, port by port; `st0` is the state
entering the cycle, `st` after its reads. -/
def writeDetail (p : Params) (cfg : List PortCfg) (st0 st : TxState)
    (writes : List (Nat × Nat × BitVec 64)) (overflow : Bool) : String :=
  let w := fun (x : Nat × Nat × BitVec 64) => s!"bank {x.1} row {x.2.1} data {hex64 x.2.2}"
  let stray := writes.filter fun x => (regionOwner? p cfg x.2.1).isNone
  let strayTxt := if stray.isEmpty || overflow then [] else
    [s!"{stray.length} write(s) outside every TX-enabled port's region, the first {w (stray.getD 0 (0, 0, 0))}"]
  let ports := (List.range p.MAX_PORTS).filter fun q =>
    !(cfgAt cfg q).rst && (st.pending.any (·.beat.port == q) || writes.any (regionOwner? p cfg ·.2.1 == some q))
  let perPort := ports.filterMap fun q =>
    let c := cfgAt cfg q
    let pt := st.ports.getD q {}
    let freedIn := (st0.ports.getD q {}).freed
    let ws := writes.filter (regionOwner? p cfg ·.2.1 == some q)
    let mine := st.pending.filter (·.beat.port == q)
    let (_, _, wOk, oOk) := portWrites p c 0 freedIn (mine.length + 1) pt mine ws
    if (if overflow then oOk else wOk) then none else
    match mine.head? with
    | none => some s!"port {q}: {ws.length} IF-RAM write(s) with no client beat waiting for them"
    | some pd =>
      let e := (beatWrites p c pt (d3Beat pt pd).pieces).mergeSort fun x y => x.1 ≤ y.1
      let o := ws.mergeSort fun x y => x.1 ≤ y.1
      if overflow then
        some s!"port {q}: {overflowWhy p c freedIn pt pd ws}"
      else
        let j := (List.range (max e.length o.length)).find? fun j => e[j]? != o[j]?
        let diff := match j with
          | some j => s!"; first difference: expected {(e[j]?.map w).getD "none"}, observed {(o[j]?.map w).getD "none"}"
          | none => ""
        let fits := beatFits p c freedIn pt e.length
        some (s!"port {q}: IF-RAM writes for its next beat waiting for them (cycle {pd.beatAt}): " ++
          s!"expected {e.length} word(s) from word {pt.w}" ++
          (if fits then "" else " (it does not fit: the overflow form, REQ-PCK-007)") ++
          s!", observed {o.length}{diff}")
  "; ".intercalate (strayTxt ++ perPort)

def readDetail (p : Params) (cfg : List PortCfg) (st : TxState) (reads : List (Nat × Nat)) : String :=
  let owned := reads.map fun (b, row) => (regionPort? p cfg row, b, row)
  let shown := 8
  let readsTxt := ", ".intercalate ((owned.take shown).map fun (o, b, row) =>
    let who := match o with | some q => s!"port {q}" | none => "no enabled port's region"
    s!"bank {b} row {row} ({who})") ++
    (if owned.length > shown then s!", ... ({owned.length} reads)" else "")
  let ports := (owned.filterMap (·.1)).eraseDups
  let next := ports.map fun q =>
    let c := cfgAt cfg q
    let pt := st.ports.getD q {}
    let (b, row) := wordAddr p c (pt.r % max 1 (c.regionWords p))
    s!"port {q} next word {pt.r} is bank {b} row {row}, {pt.w} word(s) written"
  s!"IF-RAM reads out of order or of unwritten, overwritten or skipped words: reads {readsTxt}" ++
    (if next.isEmpty then "" else "; " ++ "; ".intercalate next)

def returnDetail (st : TxState) (cycle : Nat) (rdata : List (BitVec 64)) (ruerr : List Bool) : String :=
  let due := st.inflight.filter (·.due ≤ cycle)
  let bad := due.filter fun f => !ruerr.getD f.bank false && rdata.getD f.bank 0 != f.want
  "; ".intercalate (bad.map fun f =>
    s!"port {f.port} word {f.idx} bank {f.bank}: ram_rdata {hex64 (rdata.getD f.bank 0)} " ++
      s!"without ram_uerr, but {hex64 f.want} was written")

def behindDetail (p : Params) (cfg : List PortCfg) (cycle : Nat) (st : TxState) (bp : List Bool) :
    List String :=
  (List.range p.MAX_PORTS).flatMap fun q =>
    let c := cfgAt cfg q
    let pt := st.ports.getD q {}
    let exempt := bp.getD q false || pt.bpHold > 0
    let pkts :=
      if pt.isOpen then
        pt.pkts.dropLast ++ (pt.pkts.getLast?.map (·.behindStep (2 ^ c.speed) exempt cycle)).toList
      else pt.pkts
    pkts.filterMap fun k =>
      if (k.judge).2 then none else
      let n := k.cut.getD 0
      let l := k.len.getD 0
      some (s!"port {q}: packet of {l} B cut at {n} word(s): " ++
        (if !k.behind then "the client had not fallen behind it after its frame could start (REQ-TOP-005)"
         else s!"cut at n >= ceil(L / 8) = {wordsOf l}"))

def statDetail (p : Params) (x : CycleInput p) : String :=
  let wr := (List.range statTxWrLanes).filterMap fun j =>
    if !x.stat_txw_vld.getLsbD j then none else
    let q := (lane x.stat_txw_port j).toNat
    let k := lane x.stat_txw_kind j
    let parts := (if q < p.MAX_PORTS then [] else [s!"port {q} out of range"]) ++
      (if (TxWrKind.ofCode? k).isSome then [] else [s!"kind code {k.toNat} names no kind"])
    if parts.isEmpty then none else some (s!"stat_txw lane {j}: " ++ ", ".intercalate parts)
  let rd := (List.range statTxRdLanes).filterMap fun j =>
    if !x.stat_txr_vld.getLsbD j then none else
    let q := (lane x.stat_txr_port j).toNat
    let k := lane x.stat_txr_kind j
    let parts := (if q < p.MAX_PORTS then [] else [s!"port {q} out of range"]) ++
      (if (TxRdKind.ofCode? k).isSome then [] else [s!"kind code {k.toNat} names no kind"])
    if parts.isEmpty then none else some (s!"stat_txr lane {j}: " ++ ", ".intercalate parts)
  "STAT-TX event(s) with a bad port or kind: " ++ "; ".intercalate (wr ++ rd)

def errEventDetail (p : Params) (x : CycleInput p) : String :=
  let wr := if x.err_txw_vld then [(x.err_txw_port.toNat, errTxCodesOf x.err_txw_code)] else []
  let rd : List (Nat × List ErrTxCode) := (List.range errTxRdLanes).filterMap fun j =>
    if x.err_txr_vld.getLsbD j then
      some ((lane x.err_txr_port j).toNat, errTxCodesOf (lane x.err_txr_code j))
    else none
  let count := fun (c : ErrTxCode) => rd.countP (·.2 == [c])
  let parts : List String :=
    ((wr ++ rd).filterMap fun (q, cs) =>
      if q < p.MAX_PORTS then none else some s!"event {namesTxt cs} names port {q}, out of range") ++
    (wr.filterMap fun (q, cs) =>
      if cs.all (·.isWrite) then none
      else some s!"write-side event for port {q} carries read-side code(s) {namesTxt (cs.filter (!·.isWrite))}") ++
    (rd.filterMap fun (q, cs) =>
      if cs.length ≤ 1 && cs.all (!·.isWrite) then none
      else some s!"read-side event for port {q} carries {namesTxt cs} (one read-side code each)") ++
    (if count .UERR ≤ 1 then [] else [s!"{count .UERR} UERR events in one cycle (at most 1)"]) ++
    (if count .UNDERRUN ≤ 1 then [] else [s!"{count .UNDERRUN} UNDERRUN events in one cycle (at most 1)"]) ++
    (if count .TXRD_ORDER ≤ 2 then [] else [s!"{count .TXRD_ORDER} TXRD_ORDER events in one cycle (at most 2)"]) ++
    (if count .UNDERRUN + count .TXRD_ORDER ≤ 2 then [] else
      [s!"{count .UNDERRUN} UNDERRUN and {count .TXRD_ORDER} TXRD_ORDER events in one cycle (one skip " ++
        "command and one read command)"])
  "illegal ERR-TX event(s): " ++ "; ".intercalate parts

def errMatchDetail (p : Params) (st : TxState) (i : TxIn) : String :=
  let parts := (List.range p.MAX_PORTS).flatMap fun q =>
    let pt := st.ports.getD q {}
    if pt.hadReset then [] else
    let e := pt.err
    let wrObs := e.wrObs ++ (i.errwEvents.filter (·.1 == q)).map (·.2)
    let rdQ := (i.errrEvents.filter (·.1 == q)).map (·.2)
    let uerrObs := e.uerrObs ++ (rdQ.filter (·.1.contains .UERR)).map (·.2)
    let uerrPairs := e.uerrExp.zip uerrObs
    let pairs := e.wrExp.zip wrObs
    let wrBad := match (List.range pairs.length).find? (fun j => (pairs[j]?).any fun (a, b) => a != b) with
      | some j =>
        let (a, b) := pairs.getD j ([], [])
        [s!"port {q}: ERR-TX write-side event {namesTxt b}, but the port's next beat event " ++
          s!"is {namesTxt a} (pending event {j})"]
      | none => []
    let addrBad := match uerrPairs.find? (fun (a, b) => a != b) with
      | some (a, b) =>
        [s!"port {q}: ERR-TX UERR event with addr {b} (row {b / 2 ^ p.BANK_W}, bank " ++
          s!"{b % 2 ^ p.BANK_W}), but the owed one is for the word at addr {a} (row " ++
          s!"{a / 2 ^ p.BANK_W}, bank {a % 2 ^ p.BANK_W}), the first in word order returned with " ++
          "ram_uerr in its cycle"]
      | none => []
    wrBad ++ addrBad ++
      (if uerrObs.length ≤ e.uerrExp.length then [] else
        [s!"port {q}: {uerrObs.length} UERR event(s), but only {e.uerrExp.length} owed so far (one " ++
          "per cycle whose first word in word order returned with ram_uerr is the port's)"])
  let order := (i.errrEvents.filter (·.2.1.contains .TXRD_ORDER)).map (·.1)
  "ERR-TX events disagree with the model: " ++ "; ".intercalate (parts ++
    (if order.isEmpty then [] else [s!"TXRD_ORDER on port(s) {order}"]))

/-- The first STAT-TX event of each port that disagrees with the model's
(`txStatPhase`), from the state before the phase. -/
def statMatchDetail (p : Params) (st : TxState) (i : TxIn) : String :=
  let parts := (List.range p.MAX_PORTS).flatMap fun q =>
    let pt := st.ports.getD q {}
    if pt.hadReset then [] else
    let ev := i.stat.filter (·.port == q)
    let wrObs := pt.stat.wrObs ++ ev.filterMap (·.wr)
    let rdObs := pt.stat.rdObs ++ ev.filterMap (·.rd)
    let wrBad := match (pairGroups TxWrExp.agrees pt.stat.wrExp wrObs).2.2, pt.stat.wrExp.head?, wrObs.head? with
      | false, some g, _ =>
        [s!"port {q}: STAT-TX write-side events {listTxt wrEvTxt wrObs} against the model's " ++
          s!"next beat's {listTxt wrExpTxt g}"]
      | _, _, _ => []
    let rdPairs := pt.stat.rdExp.zip rdObs
    let rdBad := match rdPairs.find? (fun (a, b) => a != b) with
      | some (a, b) => [s!"port {q}: STAT-TX read-side event {rdEvTxt b}, but the model's next is {rdEvTxt a}"]
      | none => []
    wrBad ++ rdBad
  "STAT-TX events disagree with the model: " ++ "; ".intercalate parts

def frameOrdinal (frames : Array Nat) (fs : List PtxFrame) (j : Nat) : Nat :=
  let f := fs.getD j {}
  frames.getD f.port 0 + ((fs.take j).filter (·.port == f.port)).length + 1

/-- One message per failing cause. -/
def stepMessage (p : Params) (st : State p) (x : CycleInput p) (i : TxIn) (r : TxStep)
    (c : ErrorCause) : String :=
  let cfg := x.cfg
  let ph := phases p cfg st.tx i
  let fs := r.checks.frames
  let frameTxt := fun (j : Nat) =>
    let f := fs.getD j {}
    s!"frame #{frameOrdinal st.frames fs j} on port {f.port} ({f.observed.length} B)"
  let failing := fun (bad : PtxFrame → Bool) =>
    (List.range fs.length).filter fun j => bad (fs.getD j {})
  let colTxt := fun (bad : TxChecks → Bool) (what : Nat → Nat → Column → PtxDec → TxPort → String) =>
    match firstBadColumn p cfg i.cycle ph.ret i.answer bad with
    | some (q, j, col, d, pt) => what q j col d pt
    | none => "(column not found)"
  let detail : String := match c with
    | .clientBeat => (i.beat.map (a1Detail p)).getD ""
    | .clientOverflow =>
        match i.beat with
        | none => ""
        | some b =>
          let q := b.port
          let cq := cfgAt cfg q
          let pt := (ph.port.ports.getD q {}).ahead p cq (ph.port.pending.filter (·.beat.port == q))
          let pd : Pending := { beat := b, en := cq.enTx, maxLen := cq.maxLen, beatAt := i.cycle }
          let words := (beatWrites p cq pt (d3Beat pt pd).pieces).length
          s!"beat for port {q} does not fit its region less its headroom (A2): occupancy " ++
            s!"{pt.occupancy} (beats waiting for writes included) + {words} word(s) + SEG_W {p.SEG_W} > " ++
            s!"{cq.regionWords p} region words"
    | .ramReturn => returnDetail st.tx i.cycle i.rdata i.ruerr
    | .txEnableChange =>
        let ports := (List.range p.MAX_PORTS).filter fun q =>
          !txEnableOk (cfgAt cfg q) (i.beat.any (·.port == q) || ph.behind.pending.any (·.beat.port == q))
            (ph.behind.ports.getD q {})
        "; ".intercalate (ports.map fun q =>
          let cq := cfgAt cfg q
          let pt := ph.behind.ports.getD q {}
          let frame := if pt.dec.inFrame then
              [s!"a frame of the port is in progress on IF-PTX ({pt.dec.frameRev.length} B sent so far)"]
            else []
          if cq.enTx then
            s!"cfg_port_en_tx[{q}] set during a frame of the port (A8): " ++ "; ".intercalate frame
          else
            let unsent := pt.pkts.countP (!·.frameDone)
            let parts : List String :=
              (if i.beat.any (·.port == q) then ["the client sends a beat for the port in this cycle"] else []) ++
              (if ph.behind.pending.any (·.beat.port == q) then
                ["a beat of the port still waits for its IF-RAM writes"] else []) ++
              (if pt.occupancy == 0 then [] else [s!"{pt.occupancy} word(s) in the port's region"]) ++
              (if unsent == 0 then [] else [s!"{unsent} packet(s) whose frame has not ended on IF-PTX"]) ++
              frame
            s!"cfg_port_en_tx[{q}] cleared before the port drained (A8): " ++ "; ".intercalate parts)
    | .ramWrite => writeDetail p cfg st.tx ph.rd i.writes false
    | .txOverflow => writeDetail p cfg st.tx ph.rd i.writes true
    | .ramRead => readDetail p cfg ph.ans i.reads
    | .ramReadPort =>
        let ports := (i.reads.filterMap fun (_, row) => regionOwner? p cfg row).eraseDups
        s!"IF-RAM reads of one cycle in the regions of ports {ports}: TXRD issues one read command a " ++
          "cycle, of one port"
    | .ptxEncoding => colTxt (!·.encodingOk) fun q j col d _ =>
        s!"port {q} column {j} of the answer is {columnTxt col}: not " ++
          (if d.inFrame then "a frame column (data, or /T/ then /I/)" else "an idle or start column")
    | .ptxGap => colTxt (!·.gapOk) fun q j _ d _ =>
        s!"port {q} column {j}: /S/ after a gap of {d.gap} B, D6 needs {d.need.getD 0} B"
    | .ptxStart => colTxt (!·.startOk) fun q j _ _ pt =>
        let why := match pt.next? with
          | none => "the port has no packet waiting"
          | some k => match k.sendable with
            | none => s!"its next packet ({k.bytes.length} B so far) is not sendable yet (D7)"
            | some t => s!"its next packet became sendable at cycle {t}, so its frame may start from cycle {t + 1}"
        s!"port {q} column {j}: frame started (/S/) but {why}"
    | .ptxFrame =>
        "; ".intercalate ((failing fun f => f.expected != some f.observed).map fun j =>
          let f := fs.getD j {}
          match f.expected with
          | none => s!"{frameTxt j}: no packet matches it (the port has no packet waiting, " ++
              "its words were not all read, or a cut frame not on a word boundary)"
          | some e => s!"{frameTxt j}{if f.cut then " (cut)" else ""}: {bytesDiffTxt e f.observed}")
    | .ptxFrameLength =>
        "; ".intercalate ((failing (!·.lenOk)).map fun j =>
          let f := fs.getD j {}
          s!"{frameTxt j}: L' = {f.observed.length} B, outside 64..{(cfgAt cfg f.port).maxLen} " ++
            "(cfg_max_pkt_bytes)")
    | .ptxUnderrun =>
        "; ".intercalate (((failing (!·.underrunOk)).map fun j =>
          let f := fs.getD j {}
          s!"{frameTxt j}: cut at L' = {f.observed.length} B, not a legal underrun (D8: L' a " ++
            s!"multiple of 8, n >= {(cfgAt cfg f.port).cutMin p} words, n < ceil(L / 8), " ++
            "and no read past the cut)") ++
          (if r.checks.behindOk then [] else behindDetail p cfg i.cycle ph.err i.bp))
    | .statTxEvent => statDetail p x
    | .statTxMismatch => statMatchDetail p ph.wr i
    | .errTxEvent => errEventDetail p x
    | .errTxMismatch => errMatchDetail p ph.stat i
    | _ => ""
  s!"cycle {i.cycle}: {causeName c}: {detail}"

def finalMessage (p : Params) (tx : TxState) (c : ErrorCause) : String :=
  let ports := (List.range p.MAX_PORTS).filterMap fun q => (tx.ports[q]?).map (q, ·)
  let detail : List String := match c with
    | .txIncomplete =>
        ports.filterMap fun (q, pt) =>
          let unsent := pt.pkts.filter (!·.frameDone)
          if unsent.isEmpty && !pt.dec.inFrame then none else
          some (s!"port {q}: " ++
            (if unsent.isEmpty then "" else
              let k := unsent.getD 0 {}
              s!"{unsent.length} packet(s) never sent whole on IF-PTX (the first of " ++
                s!"{k.len.getD k.bytes.length} B{if k.len.isNone then ", still open" else ""})") ++
            (if pt.dec.inFrame then
              s!"{if unsent.isEmpty then "" else ", "}a frame unfinished on IF-PTX ({pt.dec.frameRev.length} B so far)"
             else ""))
    | .statTxIncomplete =>
        ports.filterMap fun (q, pt) =>
          if pt.statsDone then none else
          let s := pt.stat
          let parts : List String :=
            (if s.wrExp.isEmpty then [] else
              [s!"write-side event(s) missing: {listTxt (listTxt wrExpTxt) s.wrExp}"]) ++
            (if s.wrObs.isEmpty then [] else [s!"write-side event(s) extra: {listTxt wrEvTxt s.wrObs}"]) ++
            (if s.rdExp.isEmpty then [] else [s!"read-side event(s) missing: {listTxt rdEvTxt s.rdExp}"]) ++
            (if s.rdObs.isEmpty then [] else [s!"read-side event(s) extra: {listTxt rdEvTxt s.rdObs}"])
          some s!"port {q}: {"; ".intercalate parts}"
    | .errTxIncomplete =>
        ports.filterMap fun (q, pt) =>
          if pt.errsDone then none else
          let e := pt.err
          let parts : List String :=
            (if e.wrExp.isEmpty then [] else
              [s!"write-side event(s) missing: {", ".intercalate (e.wrExp.map namesTxt)}"]) ++
            (if e.wrObs.isEmpty then [] else
              [s!"write-side event(s) extra: {", ".intercalate (e.wrObs.map namesTxt)}"]) ++
            (if e.uerrExp.isEmpty then [] else
              [s!"UERR event(s) missing, with addr {e.uerrExp}"]) ++
            (if e.uerrObs.isEmpty then [] else [s!"UERR event(s) extra, with addr {e.uerrObs}"]) ++
            (if e.underrunObs == e.underrunExp then [] else
              [s!"{e.underrunObs} UNDERRUN event(s) for {e.underrunExp} cut frame(s) (one each)"])
          some s!"port {q}: {"; ".intercalate parts}"
    | _ => []
  s!"end of trace: {causeName c}: {"; ".intercalate detail}"

/-! ## Step -/

def step (p : Params) (state : State p) (input : CycleInput p) :
    Vera.TestBench.StepResult (State p) (Produced p) ErrorCause :=
  let i := txInOf p input state.cycle
  let r := formal.txStep p input.cfg state.tx i
  let errors := stepErrors p i r
  { state := { tx := r.next
               cycle := state.cycle + 1
               frames := r.checks.frames.foldl (fun a f => a.modify f.port (· + 1)) state.frames
               reqHist := ((input.ptx_req_vld, input.ptx_req_port) :: state.reqHist).take (reqHistLen p) }
    output := { txIn := i
                txStep := r
                ptxSlot := ptxSlotOf i r
                txBeat := txBeatCov p input.cfg i
                txEop := fun j => (txEopCovs p i)[j.val]?
                txFrame := fun j => (r.checks.frames.map (·.cov))[j.val]?
                txStart := fun j => r.checks.startCov[j.val]?
                ptxSkip := ptxSkipNow p state input
                ptxAnswer := ptxAnswerCov p input.cfg i r
                tx := r.next }
    errors
    messages := errors.map (stepMessage p state input i r) }

/-- The end of the trace: the at-trace-end clauses on the final state. -/
def finish (p : Params) (state : State p) :
    Vera.TestBench.FinishResult ErrorCause :=
  let errors := finalErrors state.tx
  { errors
    messages := errors.map (finalMessage p state.tx) }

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

end mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.TxModel
