import mac_top_pack_unpack_pilot.spec.formal.Spec.Bytes

/-!
# Pilot B: TX model (D1 to D10)

One step per cycle over all ports. The phases, in order:

1. Read returns due this cycle join their port's read words (A7, REQ-RAM-005).
   The first word in word order returned with ram_uerr owes one ERR-TX UERR
   event (spec <errtx-uerr>).
2. The IF-PTX answer is decoded column by column (D5 to D7, D10). A frame
   that ends is judged against the port's next packet (D4, D8, D9).
3. IF-RAM reads are mapped to word indices and checked (REQ-RAM-001, 003,
   004). The first read after an underrun cut skips to the next packet.
4. IF-RAM writes are matched, per port and in beat order, against the client
   beats waiting for them, each parsed by D3 when its writes come
   (REQ-RAM-001, 002). A beat's words come in one cycle, at any delay after the
   beat; the exact 1-cycle write of REQ-PCK-005 is a tx_pack requirement
   (Step 1). Each beat is judged against the occupancy entering the cycle of
   its writes (REQ-PCK-007, spec <req-pck-007>): a beat that fits is written
   whole, and the first that does not fit takes the overflow form.
5. STAT-TX and ERR-TX events are matched against the model's, event by event
   (spec <statistics>, <check-error-events>).
6. Each open packet is checked for the client falling behind (REQ-TOP-005),
   and this cycle's txc_bp sets which cycles count; a cut packet, once closed,
   is judged against falling behind and its length (D8).
7. cfg_port_rst and a rising cfg_port_en_tx close the port's context. A8
   (spec <a8>): cfg_port_en_tx falls only on a drained port and never falls or
   rises while a frame of the port is in progress on IF-PTX.
8. This cycle's beat waits for its writes, and is judged against A2.

When a frame is cut and where are design dependent (D8). A cut is legal only
for a packet the client fell behind after its frame could start. Which beat
overflows varies by design only through the MAC's reads (REQ-PCK-007): it is
the first beat whose words do not fit, by the occupancy at the cycle its words
are written; no beat that fits is dropped. Occupancy is words written less
words read or skipped, as the IF-RAM pins show them, where the rest of a
packet whose cut frame was seen is skipped. Under A2 every beat fits, so an
overflow happens only on a trace that breaks A2 on purpose (card 12, card 22).

Every frame is judged against the packet as the client sent it on txc_data
(D1 to D3), not against the buffer: a word read with ram_uerr is sent as read
(D9), every other byte must be the client's. So a beat the MAC fails to write,
or writes to the wrong row, shows on IF-PTX as well as on IF-RAM.
-/

namespace mac_top_pack_unpack_pilot.spec.formal

open eth_mac_crc_pilot.spec.formal (crc32)

/-- REQ-RAM-001: bank and row of word i of a port. -/
def wordAddr (p : Params) (c : PortCfg) (i : Nat) : Nat × Nat :=
  (i % p.IN_W, c.base + (i / p.IN_W) % c.size)

def TxState.init (p : Params) : TxState :=
  { ports := Array.replicate p.MAX_PORTS {}, ram := Array.replicate p.bufWords 0 }

/-! ## Packets -/

/-- E: the index after the packet's last word, once it is closed. -/
def TxPkt.endIdx? (k : TxPkt) : Option Nat := k.len.map fun l => k.start + wordsOf l

/-- Word i belongs to the packet. An open packet owns every word from its
start. -/
def TxPkt.contains (k : TxPkt) (i : Nat) : Bool := k.start ≤ i && k.endIdx?.all (i < ·)

/-- D7: once its first beat is written, sendable when `start` words
(cfg_stream_thres segments), or all its words, are written. Applied after
each beat's writes, so the first beat is always in. Records t0 and W0
(REQ-TOP-005). -/
def TxPkt.markSendable (start cycle : Nat) (k : TxPkt) : TxPkt :=
  if k.sendable.isNone && (k.len.isSome || start ≤ wordsOf k.bytes.length) then
    { k with sendable := some cycle, w0 := wordsOf k.bytes.length }
  else k

/-- The packet whose frame comes next on IF-PTX. -/
def TxPort.next? (pt : TxPort) : Option TxPkt := pt.pkts.find? (!·.frameDone)

/-- The first word index not yet freed: the next read, moved past the rest of
each packet whose cut frame was seen. -/
def TxPort.freed (pt : TxPort) : Nat :=
  pt.pkts.foldl
    (fun f k => if k.contains f && k.frameDone && k.cut.isSome then k.endIdx?.getD pt.w else f)
    pt.r

/-- A2: words of the port's region in use. -/
def TxPort.occupancy (pt : TxPort) : Nat := pt.w - pt.freed

/-! ## D3: packets from a beat -/

/-- A packet's part in one beat. -/
structure Piece where
  /-- Continues the packet open before the beat. -/
  cont : Bool := false
  /-- The packet's bytes through the beat. -/
  bytes : Bytes := []
  /-- Status BAD and fcs_ctrl, if it closed in the beat. -/
  close : Option (Bool × FcsCtrl) := none
  deriving DecidableEq, Repr, Inhabited

/-- A packet that closed in its own beat with L < 64: a runt closed by its own
EOP (D3 rule 3, A1), or a sequence error closed by SOP_IN_PKT under 64 bytes
with its appended SOP segment, possible only at SEG_W = 4 (spec <req-pck-011>).
Neither is ever written (spec <req-pck-004>, <req-pck-011>). -/
def Piece.runt (pc : Piece) : Bool := !pc.cont && pc.close.isSome && pc.bytes.length < 64

/-- D3 context while reading one beat's segments. -/
structure D3Acc where
  /-- The open packet: whether it continues one from before the beat, and its
  bytes. -/
  cur : Option (Bool × Bytes) := none
  skip : Bool := false
  /-- Closed pieces in order. -/
  pieces : List Piece := []
  /-- The beat's STAT-TX write-side events (spec
  <stat-tx-statistics-events-from-tx-pack-t>), in wire order. -/
  evs : List TxWrExp := []
  /-- A segment came outside a packet (SEG_OUTSIDE). -/
  segOutside : Bool := false
  /-- A SOP segment came inside a packet (SOP_IN_PKT). -/
  sopInPkt : Bool := false
  deriving Inhabited

/-- A write-side event of a packet with these bytes: its L and DA class. -/
def pktEv (kind : TxWrKind) (bs : Bytes) : TxWrExp :=
  { kind, len := some bs.length, da := some (daBits bs) }

/-- D3 rules 3 and 5 (spec <d3-r3>, <d3-r5>): append a segment to the open
packet. A segment that makes L > cfg_max_pkt_bytes is appended and the packet
closes BAD, which raises OVERSIZE with that L, up to cfg_max_pkt_bytes +
8 × SEG_W (<stattx-oversize>, <errtx-oversize>); the segments after it up to
the next SOP are discarded. A packet its own EOP closes with L < 64 raises RUNT
(<stattx-runt>), one with fcs_ctrl CORRUPT raises CORRUPT (<stattx-corrupt>). -/
def d3Append (maxLen : Nat) (a : D3Acc) (cont : Bool) (bs : Bytes) (s : Seg) : D3Acc :=
  let all := bs ++ s.bytes
  if all.length > maxLen then
    { a with cur := none, skip := true
             pieces := a.pieces ++ [{ cont, bytes := all, close := some (true, .GENERATE) }]
             evs := a.evs ++ [pktEv .OVERSIZE all] }
  else if s.eop then
    let ev : List TxWrExp :=
      if all.length < 64 then [pktEv .RUNT all]
      else if s.fcs == .CORRUPT then [pktEv .CORRUPT all]
      else []
    { a with cur := none, pieces := a.pieces ++ [{ cont, bytes := all, close := some (false, s.fcs) }]
             evs := a.evs ++ ev }
  else { a with cur := some (cont, all) }

/-- D3 rules 1 to 5 for one segment (spec <d3>), with cfg_port_en_tx and
cfg_max_pkt_bytes sampled with the beat. Rule 1 with the port disabled raises
DISABLED (<stattx-disabled>); a beat naming an id inside a wider enabled port
is a disabled port's beat (spec <d1>). Rule 4 (spec <d3-r4>) appends the SOP
segment's bytes to the open packet and closes it BAD as a sequence error,
whatever its length (spec <req-pck-011>): one SEQ event with L including the
appended segment (<stattx-seq>), never RUNT, FRAMING or OVERSIZE, even when
the appended segment passes cfg_max_pkt_bytes (rule 4 only when both rules
apply; impact_rev615.md Q15). The segments after it up to the next SOP are
discarded. -/
def d3Seg (en : Bool) (maxLen : Nat) (a : D3Acc) (s : Seg) : D3Acc :=
  match a.cur with
  | none =>
      if s.sop then
        if en then d3Append maxLen { a with skip := false } false [] s
        else { a with skip := true, evs := a.evs ++ [{ kind := .DISABLED }] }
      else if a.skip then a
      else { a with segOutside := true }
  | some (cont, bs) =>
      if s.sop then
        let all := bs ++ s.bytes
        { a with cur := none, skip := true, sopInPkt := true
                 pieces := a.pieces ++ [{ cont, bytes := all, close := some (true, .GENERATE) }]
                 evs := a.evs ++ [pktEv .SEQ all] }
      else d3Append maxLen a cont bs s

/-- D3 over one beat from the port's context (spec <d1>, <d3>). FRAMING is
raised once a beat with SEG_OUTSIDE or BEAT_RULE (<stattx-framing>), after the
beat's packet events. -/
def d3Beat (pt : TxPort) (pd : Pending) : D3Acc :=
  let openBytes := if pt.isOpen then (pt.pkts.getLast?.map (·.bytes)).getD [] else []
  let init : D3Acc := { cur := if pt.isOpen then some (true, openBytes) else none, skip := pt.skip }
  let a := pd.beat.segs.foldl (d3Seg pd.en pd.maxLen) init
  let a : D3Acc := match a.cur with
    | some (cont, bs) => { a with pieces := a.pieces ++ [{ cont, bytes := bs }] }
    | none => a
  { a with evs := a.evs ++ if a.segOutside || pd.beat.beatRule then [{ kind := .FRAMING }] else [] }

/-- ERR-TX write side: the codes a beat raises, by D1 and D3
(spec <errtx-sop-in-pkt>, <errtx-seg-outside>, <errtx-beat-rule>, <errtx-runt>,
<errtx-oversize>, <errtx-tx-disabled>). A sequence error raises SOP_IN_PKT,
never RUNT (spec <req-pck-011>). CORRUPT is a STAT kind, not an error code. -/
def beatErrCodes (pd : Pending) (a : D3Acc) : List ErrTxCode :=
  let has := fun (k : TxWrKind) => a.evs.any (·.kind == k)
  ErrTxCode.all.filter fun
    | .SOP_IN_PKT => a.sopInPkt
    | .SEG_OUTSIDE => a.segOutside
    | .BEAT_RULE => pd.beat.beatRule
    | .RUNT => has .RUNT
    | .OVERSIZE => has .OVERSIZE
    | .TX_DISABLED => has .DISABLED
    | _ => false

/-- The port owes the beat's STAT-TX write-side events, if any, as one group
(spec <stat-tx-statistics-events-from-tx-pack-t>). -/
def TxPort.expectStat (evs : List TxWrExp) (pt : TxPort) : TxPort :=
  if evs.isEmpty then pt else { pt with stat := { pt.stat with wrExp := pt.stat.wrExp ++ [evs] } }

/-- The port owes one more write-side ERR-TX event, if the beat raised a code.
-/
def TxPort.expectErr (cs : List ErrTxCode) (pt : TxPort) : TxPort :=
  if cs.isEmpty then pt else { pt with err := { pt.err with wrExp := pt.err.wrExp ++ [cs] } }

/-- The words of a piece the beat writes. The open packet holds whole words,
because a non-EOP segment is full. -/
def Piece.newWords (pt : TxPort) (pc : Piece) : List (BitVec 64) :=
  let prior := if pc.cont then wordsOf ((pt.pkts.getLast?.map (·.bytes.length)).getD 0) else 0
  if pc.runt then [] else (chunkWords pc.bytes).drop prior

/-- REQ-RAM-001, 002: the beat's writes as bank, row and data, from the port's
next word on. -/
def beatWrites (p : Params) (c : PortCfg) (pt : TxPort) (pieces : List Piece) :
    List (Nat × Nat × BitVec 64) :=
  let words := pieces.flatMap (·.newWords pt)
  ((List.range words.length).zip words).map fun (j, d) =>
    let (b, row) := wordAddr p c (pt.w + j)
    (b, row, d)

/-- The beat's pieces join the port's packets, at the cycle of its writes;
`beatAt` is the beat's cycle (REQ-TOP-013 tracker). -/
def applyPieces (start cycle beatAt : Nat) (pt : TxPort) (a : D3Acc) : TxPort :=
  let (pkts, w) := a.pieces.foldl
    (fun (acc : List TxPkt × Nat) pc =>
      let (pkts, w) := acc
      let nw := (pc.newWords pt).length
      let close := fun (k : TxPkt) => match pc.close with
        | some (bad, fcs) => { k with len := some pc.bytes.length, bad, fcs }
        | none => k
      if pc.runt then (pkts, w)
      else if pc.cont then
        (pkts.dropLast ++ (pkts.getLast?.map fun k => close { k with bytes := pc.bytes }).toList,
         w + nw)
      else (pkts ++ [close { start := w, sopAt := beatAt, bytes := pc.bytes }], w + nw))
    (pt.pkts, pt.w)
  TxPort.expectStat a.evs
    { pt with pkts := pkts.map (·.markSendable start cycle), w, isOpen := a.cur.isSome, skip := a.skip }

/-- A beat written as D3 parses it (spec <d3>): its pieces join the port's
packets and it owes its write-side ERR-TX event. -/
def consumeBeat (p : Params) (c : PortCfg) (cycle : Nat) (pt : TxPort) (pd : Pending) : TxPort :=
  let a := d3Beat pt pd
  (applyPieces (c.startWords p) cycle pd.beatAt pt a).expectErr (beatErrCodes pd a)

/-- REQ-PCK-007 (spec <req-pck-007>, <d3-r4>): the piece the overflow beat
still writes. With a packet P open, the beat's first valid segment goes into
the region's one segment of headroom as P's EOP segment and P ends BAD: a
continuation segment as the overflow end, a SOP segment by D3 rule 4 as usual
(a sequence error, its L including the SOP segment; "an SOP segment does too,
by D3 rule 4"). So every forced end writes a segment. With no packet open
nothing is written. -/
def overflowPiece? (pt : TxPort) (pd : Pending) : Option Piece :=
  if !pt.isOpen then none else
  match pd.beat.segs.head?, pt.pkts.getLast? with
  | some s, some k => some { cont := true, bytes := k.bytes ++ s.bytes, close := some (true, .GENERATE) }
  | _, _ => none

/-- REQ-PCK-007: the writes of the overflow beat: those of its
`overflowPiece?`, none otherwise. -/
def overflowWrites (p : Params) (c : PortCfg) (pt : TxPort) (pd : Pending) :
    List (Nat × Nat × BitVec 64) :=
  beatWrites p c pt (overflowPiece? pt pd).toList

/-- REQ-PCK-007 (spec <req-pck-007>, <d3-r4>), the overflow form of a beat. The
overflow beat is the first beat whose words do not fit the region's free words
less SEG_W, by the occupancy at the cycle its words are written (`beatFits`);
under A2 there is none, so it occurs only on the traces that break A2 on
purpose (card 12, card 22; impact_rev615.md Q8: S1-OB-22 is the tx_pack check
that counts). It is not written, except its first segment when a packet P is
open (`overflowPiece?`): that segment is written into the headroom as P's EOP
segment and P ends with status BAD.

- A continuation segment: P raises one OVERFLOW event with its L
  (<stattx-overflow>).
- A SOP segment: D3 rule 4 applies as usual, P raises one SEQ event with L
  including the SOP segment (<stattx-seq>, <req-pck-011>), and the beat's
  ERR-TX event carries SOP_IN_PKT.

The rest of the beat and every segment up to the next SOP are discarded. A
packet whose SOP is in the rest of the beat (or in its first segment with no
packet open) has no written word: it is discarded whole, never sent, and
raises one OVERFLOW event with no len or DA compared. The beat's ERR-TX event
carries OVERFLOW (<errtx-overflow>). An SOP discarded with the port disabled
raises DISABLED (and TX_DISABLED) by D3 rule 1, as usual. -/
def overflowBeat (start cycle : Nat) (pd : Pending) (pt : TxPort) : TxPort :=
  let pc? := overflowPiece? pt pd
  let nw := ((pc?.map (·.newWords pt)).getD []).length
  let firstSop := pd.beat.segs.head?.any (·.sop)
  let seq := pt.isOpen && firstSop
  let (pkts, openEv) : List TxPkt × List TxWrExp :=
    if pt.isOpen then
      match pt.pkts.getLast? with
      | some k =>
        let bytes := (pc?.map (·.bytes)).getD k.bytes
        (pt.pkts.dropLast ++ [{ k with bytes, len := some bytes.length, bad := true }],
         [pktEv (if seq then .SEQ else .OVERFLOW) bytes])
      | none => (pt.pkts, [])
    else (pt.pkts, [])
  let sops := pd.beat.segs.countP (·.sop) - (if seq then 1 else 0)
  let sopEvs : List TxWrExp :=
    List.replicate sops (if pd.en then { kind := .OVERFLOW } else { kind := .DISABLED })
  let codes := ErrTxCode.all.filter fun
    | .SOP_IN_PKT => seq
    | .OVERFLOW => true
    | .TX_DISABLED => !pd.en && sops > 0
    | _ => false
  (TxPort.expectErr codes
    { pt with pkts := pkts.map (·.markSendable start cycle), w := pt.w + nw, isOpen := false
              skip := true }).expectStat
    (openEv ++ sopEvs)

/-- `sub`, write by write, among `ws`; gives `ws` without them. -/
def takeWrites (sub ws : List (Nat × Nat × BitVec 64)) : Option (List (Nat × Nat × BitVec 64)) :=
  sub.foldl (fun acc x => acc.bind fun ws => if ws.contains x then some (ws.erase x) else none) (some ws)

/-- REQ-PCK-007 (spec <req-pck-007>, <req-pck-006>): a beat of `nw` words fits
its port's region less its one segment (SEG_W words) of headroom, by the
occupancy at the cycle its words are written, as the IF-RAM pins show it: the
words written before that cycle and by the port's earlier beats written in it
(`pt.w`), less the words read or skipped before that cycle (`freedIn`, the
port's `TxPort.freed` entering the cycle; a skip is the rest of a packet whose
cut frame was seen on IF-PTX). A beat that writes no word fits. -/
def beatFits (p : Params) (c : PortCfg) (freedIn : Nat) (pt : TxPort) (nw : Nat) : Bool :=
  nw == 0 || (pt.w - freedIn) + nw + p.SEG_W ≤ c.regionWords p

/-- Phase 4 for one port (REQ-RAM-001, 002, REQ-PCK-007; spec <req-ram-001>,
<req-ram-002>, <req-pck-007>): the port's writes of the cycle, `ws`, against
its beats waiting for writes, in beat order. Each beat, parsed by D3 from the
port's context when its turn comes, is written whole in one cycle at any
delay: its words must all be among `ws`. A beat with no word is written at
once. `freedIn` is the port's words read or skipped before the cycle
(`beatFits`). Gives the port, its beats still waiting, and two verdicts:

- writes: every write of the port is a word of its beats, in beat order, the
  overflow beat in its overflow form;
- overflow (REQ-PCK-007, E4): the overflow beat is the first beat whose words
  do not fit (`beatFits`) by the occupancy at the cycle its words are written,
  and no beat that fits is dropped. Judged on every trace; under A2 every beat
  fits, so it fails there when a beat is dropped.
  - A beat that fits must be written whole. Its headroom write instead, or a
    later beat's writes before it, drops a beat that fits: the verdict fails.
  - A beat that does not fit takes the overflow form (`overflowBeat`): its
    first segment's headroom write when a packet is open, nothing otherwise.
    Written whole instead, the verdict fails.
  - A beat with no packet open is dropped with no write, which shows only when
    a later beat's writes come first; the cycle the MAC dropped it is then
    unknown, between the first cycle it waited at the head and now, and the
    occupancy only fell in between. So it is legal exactly when it did not fit
    entering that first cycle (`Pending.fitAtHead`).

The model goes on as the MAC did: a beat taken in the overflow form (its
headroom write, or dropped with no write and no packet open while it did not
fit) is `overflowBeat`; any other beat left unwritten keeps the client's bytes
(so its frame is judged against them), as a MAC that failed to write it would. A write the waiting beats do not
explain fails the writes verdict; the head beat is then taken as written, so
one fault is not reported again. -/
def portWrites (p : Params) (c : PortCfg) (cycle freedIn : Nat) :
    Nat → TxPort → List Pending → List (Nat × Nat × BitVec 64) →
      TxPort × List Pending × Bool × Bool
  | 0, pt, pend, ws => (pt, pend, ws.isEmpty, true)
  | _ + 1, pt, [], ws => (pt, [], ws.isEmpty, true)
  | fuel + 1, pt, pd :: rest, ws =>
    let e := beatWrites p c pt (d3Beat pt pd).pieces
    let o := overflowWrites p c pt pd
    let fitsNow := beatFits p c freedIn pt e.length
    let fitFirst := pd.fitAtHead.getD fitsNow
    let written := consumeBeat p c cycle pt pd
    let dropped := overflowBeat (c.startWords p) cycle pd pt
    let headroom := if o.isEmpty then none else takeWrites o ws
    -- The overflow beat in its overflow form: its headroom write.
    match (if fitsNow then none else headroom) with
    | some ws' => portWrites p c cycle freedIn fuel dropped rest ws'
    | none =>
    match takeWrites e ws with
    | some ws' =>
      if fitsNow then portWrites p c cycle freedIn fuel written rest ws'
      else
        -- A beat that does not fit, written whole.
        let (pt', left, wOk, _) := portWrites p c cycle freedIn fuel written rest ws'
        (pt', left, wOk, false)
    | none =>
      if ws.isEmpty then (pt, { pd with fitAtHead := some fitFirst } :: rest, true, true) else
      match headroom with
      | some ws' =>
        -- The headroom write of a beat that fits: a beat that fits dropped.
        let (pt', left, wOk, _) := portWrites p c cycle freedIn fuel dropped rest ws'
        (pt', left, wOk, false)
      | none =>
        if o.isEmpty && !fitFirst then
          -- The overflow beat with no packet open: dropped with no write.
          portWrites p c cycle freedIn fuel dropped rest ws
        else
          -- A beat that fits, or an overflow beat with a packet open but no
          -- headroom write, left unwritten (a later beat's writes come first):
          -- never legal. It keeps the client's bytes.
          let later := match rest.head? with
            | some pd2 =>
              let e2 := beatWrites p c written (d3Beat written pd2).pieces
              !e2.isEmpty && (takeWrites e2 ws).isSome
            | none => false
          if later then
            let (pt', left, wOk, _) := portWrites p c cycle freedIn fuel written rest ws
            (pt', left, wOk, false)
          else (written, rest, false, true)

/-- The TX-enabled port whose buffer region holds a row, in reset or not. -/
def regionOwner? (p : Params) (cfg : List PortCfg) (row : Nat) : Option Nat :=
  (List.range p.MAX_PORTS).find? fun q =>
    let c := cfgAt cfg q
    c.enTx && c.base ≤ row && row < c.base + c.size

/-- Phase 4: the cycle's IF-RAM writes against the beats waiting for them,
port by port (`portWrites`), each port's occupancy taken entering the cycle
from `st0`, the state before the cycle's phases. A write outside every
TX-enabled port's region fails (REQ-RAM-001); writes of a port in cfg_port_rst
are not judged, and its waiting beats are dropped (A8: nothing is owed for
it). Gives the writes' verdict and the overflow verdict. -/
def writePhase (p : Params) (cfg : List PortCfg) (cycle : Nat) (st0 st : TxState)
    (writes : List (Nat × Nat × BitVec 64)) : TxState × Bool × Bool :=
  let ram := writes.foldl (fun ram (b, row, d) => ram.setIfInBounds (b + row * p.IN_W) d) st.ram
  let pending := st.pending.filter fun pd => !(cfgAt cfg pd.beat.port).rst
  let owner := fun (w : Nat × Nat × BitVec 64) => regionOwner? p cfg w.2.1
  let stray := writes.any fun w => (owner w).isNone
  (List.range p.MAX_PORTS).foldl
    (fun (acc : TxState × Bool × Bool) q =>
      let (st, wOk, oOk) := acc
      let c := cfgAt cfg q
      let ws := writes.filter fun w => owner w == some q
      let mine := st.pending.filter (·.beat.port == q)
      if c.rst || (mine.isEmpty && ws.isEmpty) then acc else
      let (pt, left, w1, o1) := portWrites p c cycle (st0.ports.getD q {}).freed (mine.length + 1)
        (st.ports.getD q {}) mine ws
      ({ st with ports := st.ports.setIfInBounds q pt
                 pending := st.pending.filter (·.beat.port != q) ++ left },
       wOk && w1, oOk && o1))
    ({ st with ram, pending }, !stray, true)

/-! ## Reads -/

/-- The enabled port whose TX buffer region holds a row. -/
def regionPort? (p : Params) (cfg : List PortCfg) (row : Nat) : Option Nat :=
  (List.range p.MAX_PORTS).find? fun q =>
    let c := cfgAt cfg q
    c.enTx && !c.rst && c.base ≤ row && row < c.base + c.size

/-- D8, REQ-RAM-003: after n >= max(8, cfg_stream_thres × SEG_W) words of a
closed packet, the reads may
skip to its end E, which cuts its frame at n words. Gives the port with the
cut recorded and E. -/
def jumpTarget? (cutMin : Nat) (pt : TxPort) : Option (TxPort × Nat) :=
  match pt.pkts.findIdx? (·.contains pt.r) with
  | none => none
  | some j =>
    let k := pt.pkts.getD j {}
    let n := pt.r - k.start
    match k.endIdx? with
    | some e =>
        if cutMin ≤ n && k.cut.all (· == n) then
          some ({ pt with r := e, pkts := pt.pkts.set j { k with cut := some n } }, e)
        else none
    | none => none

/-- Phase 3 for one port: its reads as region position, bank and row, taken in
word order. Each must be the next word, or the first word of the next packet
after an underrun cut; written (REQ-RAM-003), not overwritten, and not an
unsent word of a cut frame (REQ-RAM-004). -/
def readRun (p : Params) (c : PortCfg) (cycle : Nat) (ram : Array (BitVec 64)) (q : Nat) :
    Nat → TxPort → List (Nat × Nat × Nat) → TxPort × Bool × List Inflight
  | 0, pt, _ => (pt, true, [])
  | _, pt, [] => (pt, true, [])
  | fuel + 1, pt, rs@(r0 :: _) =>
    let rw := c.regionWords p
    let find := fun (i : Nat) => rs.find? (·.1 == i % rw)
    let rel := fun (s : Nat × Nat × Nat) => (s.1 + rw - pt.r % rw) % rw
    let nearest := rs.foldl (fun best s => if rel s < rel best then s else best) r0
    let unexpected := (pt, pt.r + rel nearest, nearest, false)
    let (pt, idx, sel, inOrder) : TxPort × Nat × (Nat × Nat × Nat) × Bool :=
      match (if pt.w ≤ pt.r + rw then find pt.r else none) with
      | some s => (pt, pt.r, s, true)
      | none =>
        match jumpTarget? (c.cutMin p) pt with
        | some (pt', e) =>
          match find e with
          | some s => (pt', e, s, true)
          | none => unexpected
        | none => unexpected
    let (_, b, row) := sel
    let written := idx < pt.w && pt.w ≤ idx + rw
    let sent := pt.pkts.all fun k => !k.contains idx || k.cut.all (idx < k.start + ·)
    let addr := b + row * p.IN_W
    let fl : Inflight :=
      { due := cycle + p.TX_DF_MEM_RD_LAT, port := q, idx, bank := b, row, want := ram.getD addr 0 }
    let (pt, ok, fls) := readRun p c cycle ram q fuel { pt with r := idx + 1 } (rs.erase sel)
    (pt, inOrder && written && sent && ok, fl :: fls)

/-- Phase 3: every read is in an enabled port's region and in order. -/
def readPhase (p : Params) (cfg : List PortCfg) (cycle : Nat) (st : TxState)
    (reads : List (Nat × Nat)) : TxState × Bool :=
  let owned := reads.map fun (b, row) => (regionPort? p cfg row, b, row)
  (List.range p.MAX_PORTS).foldl
    (fun (acc : TxState × Bool) q =>
      let (st, ok) := acc
      let c := cfgAt cfg q
      let rs := owned.filterMap fun (o, b, row) =>
        if o == some q then some ((row - c.base) * p.IN_W + b, b, row) else none
      if rs.isEmpty then acc else
      let (pt, okq, fls) := readRun p c cycle st.ram q rs.length (st.ports.getD q {}) rs
      ({ st with ports := st.ports.setIfInBounds q pt, inflight := st.inflight ++ fls }, ok && okq))
    (st, owned.all (·.1.isSome))

/-- TXRD (spec <txrd-rd-vld-rd-port-rd-nw>, <errtx-uerr>): mac_core issues at most
one read command a cycle, of one port, so the IF-RAM reads of a cycle all lie
in one TX-enabled port's region, and the words returned in a cycle belong to
one port. -/
def readsOnePort (p : Params) (cfg : List PortCfg) (reads : List (Nat × Nat)) : Bool :=
  (reads.filterMap fun (_, row) => regionOwner? p cfg row).eraseDups.length ≤ 1

/-- A word returned for a port: kept for its packet's frame, the packet marked
when the word has ram_uerr (D9). A word of no packet left (one dropped by a
reset) is not kept. -/
def TxPort.returned (pt : TxPort) (w : RdWord) : TxPort :=
  match pt.pkts.findIdx? (·.contains w.idx) with
  | none => pt
  | some j =>
    let k := pt.pkts.getD j {}
    let pt := { pt with rd := pt.rd ++ [w] }
    if w.uerr && !k.uerrSeen then { pt with pkts := pt.pkts.set j { k with uerrSeen := true } }
    else pt

/-- Phase 1: reads due this cycle return their words. A7: a word without
ram_uerr is the one written. ERR-TX UERR (spec <errtx-uerr>,
<err-tx-and-err-rx-error-events-to-csr-mo>): at most one event per cycle, for
the first word in word order among the words returned in the cycle with
ram_uerr, owed to that word's port with addr {row, bank}. The reads of a cycle
are of one port (`readsOnePort`, clause `ramReadsOnePort`), so the words
returned in a cycle belong to one port, and word order is word index order,
the order they were read in (`readPhase`). Words of no packet (dropped by a
reset) are left out.
A packet with ram_uerr words in two cycles owes two events; a second packet's
word in the same cycle owes none (impact_rev615.md Q13). -/
def returnPhase (p : Params) (cycle : Nat) (st : TxState) (rdata : List (BitVec 64))
    (ruerr : List Bool) : TxState × Bool :=
  let (due, rest) := st.inflight.partition (·.due ≤ cycle)
  let first := due.find? fun f =>
    ruerr.getD f.bank false && (st.ports.getD f.port {}).pkts.any (·.contains f.idx)
  let (ports, ok) := due.foldl
    (fun (acc : Array TxPort × Bool) f =>
      let (ports, ok) := acc
      let data := rdata.getD f.bank 0
      let u := ruerr.getD f.bank false
      (ports.modify f.port (·.returned { idx := f.idx, data, uerr := u, addr := uerrAddr p f.row f.bank }),
       ok && (u || data == f.want)))
    (st.ports, true)
  let ports := match first with
    | some f => ports.modify f.port fun pt =>
        { pt with err := { pt.err with uerrExp := pt.err.uerrExp ++ [uerrAddr p f.row f.bank] } }
    | none => ports
  ({ st with ports, inflight := rest }, ok)

/-! ## IF-PTX: frames and gaps -/

/-- The lanes of a column inside a frame. Gives the frame bytes, last first,
and `none` if the frame goes on, `some (some k)` for /T/ in lane k followed
by /I/, `some none` for any other control code. -/
def frameLanes : Bytes → List Lane → Nat → Bytes × Option (Option Nat)
  | rev, [], _ => (rev, none)
  | rev, l :: rest, k =>
    if !l.ctrl then frameLanes (l.byte :: rev) rest (k + 1)
    else if l.byte == Code.term && rest.all (·.isCtl Code.idle) then (rev, some (some k))
    else (rev, some none)

/-- `TxFrameCov`'s cross fields, for a port of configuration c. -/
def TxFrameCov.withCrosses (v : TxFrameCov) (c : PortCfg) : TxFrameCov :=
  let s := c.speed
  { v with fcsSpeed := 4 * v.fcs.toNat + s, mod8Speed := 4 * v.lenMod8 + s, daSpeed := 4 * v.da + s
           portSpeed := 4 * v.port.toNat + s, cutSpeed := if v.cut then 1 + s else 0
           uerrSpeed := if v.uerr then 1 + s else 0, cutThres := if v.cut then 1 + v.thres else 0
           uerrCut := v.uerr && v.cut }

/-- REQ-PTX-003 (spec <req-ptx-003>): a frame of L' bytes is 64 to
cfg_max_pkt_bytes long, except one of a packet with status BAD closed by D3
rule 4 or 5, which ends with the segment it appends and can reach
cfg_max_pkt_bytes + 8 × SEG_W (sent with ~FCS). `bad` is the status of the
packet the frame matches (false with none). -/
def frameLenOk (p : Params) (c : PortCfg) (bad : Bool) (len : Nat) : Bool :=
  64 ≤ len && len ≤ c.maxLen + (if bad then p.segBytes else 0)

/-- D4, D8, D9, REQ-TOP-001: a frame of port q that ended, against port q's
next packet, so port q's frames are its own packets in order. Whole if L' is
the packet's L, otherwise cut by underrun at n = L' / 8 words. The bytes are
the client's (D1 to D3), except that a word read with ram_uerr is sent as
read (D9). Every word of the frame must have been read. -/
def frameEnd (p : Params) (c : PortCfg) (q : Nat) (pt : TxPort) (observed : Bytes) :
    TxPort × PtxFrame :=
  let len := observed.length
  let frame : PtxFrame := { port := q, observed, lenOk := frameLenOk p c false len }
  let cov : TxFrameCov := { port := BitVec.ofNat portW q, speed := BitVec.ofNat speedW c.speed
                            sent := len, thres := c.thres }
  match pt.pkts.findIdx? (!·.frameDone) with
  | none => (pt, { frame with expected := none, cov := cov.withCrosses c })
  | some i =>
    let k := pt.pkts.getD i {}
    let whole := k.len == some len
    let n := if whole then wordsOf len else len / 8
    let words := (List.range n).map fun j => pt.rd.find? (·.idx == k.start + j)
    let ws := words.filterMap id
    let complete := words.all Option.isSome
    let rb := ((List.range n).zip words).flatMap fun (j, w) =>
      match w with
      | some w => if w.uerr then bytesOfWord w.data else (k.bytes.drop (8 * j)).take 8
      | none => (k.bytes.drop (8 * j)).take 8
    let uerr := ws.any (·.uerr)
    let (mc, bc) := daBits k.bytes
    -- STAT-TX read side (spec <stattx-ok>, <stattx-underrun>, <stattx-uerr>):
    -- a CORRUPT or BAD packet raises no read-side event, whether it is sent
    -- with ~FCS' or cut by underrun, UERR included (fcs_ctrl and status take
    -- precedence over UNDERRUN and UERR, spec <interfaces-of-the-rtl-blocks-p25>);
    -- any other cut frame raises UNDERRUN with L' = 8n (UNDERRUN takes
    -- precedence over UERR). The ERR-TX UNDERRUN event is owed either way.
    let (expected, underrunOk, ev) : Option Bytes × Bool × Option TxRdEv :=
      if whole then
        let body := rb.take (len - 4)
        let corrupt := k.fcs == .CORRUPT
        let fcs :=
          if uerr || k.bad || corrupt then fcsBytes (~~~ crc32 body)
          else if k.fcs == .PASS then (rb.drop (len - 4)).take 4
          else fcsBytes (crc32 body)
        let ev : Option TxRdEv :=
          if k.bad || corrupt then none
          else some { kind := if uerr then .UERR else .OK, len, mc, bc }
        (if complete then some (body ++ fcs) else none, k.cut.isNone, ev)
      else
        let body := rb.take (8 * n - 4)
        (if complete && len % 8 == 0 then some (body ++ fcsBytes (~~~ crc32 body)) else none,
         len % 8 == 0 && c.cutMin p ≤ n && k.len.all (n < wordsOf ·) && k.cut.all (· == n) &&
           (pt.r ≤ k.start + n || k.cut.isSome),
         if k.bad || k.fcs == .CORRUPT then none else some { kind := .UNDERRUN, len, mc, bc })
    let k' := { k with frameDone := true, cut := if whole then k.cut else some n }
    -- A cut frame: its packet's rest is skipped, which raises one ERR-TX
    -- UNDERRUN (spec <errtx-underrun>).
    let err := if whole then pt.err else { pt.err with underrunExp := pt.err.underrunExp + 1 }
    let l := k.len.getD len
    let cov := { cov with len := l, lenMod8 := l % 8, segSize := segSizeCode p l, fcs := k.fcs.code
                          cut := !whole, n := if whole then 0 else n, uerr := uerr || k.uerrSeen
                          bad := k.bad, da := daClass k.bytes }
    let cov := cov.withCrosses c
    ({ pt with pkts := pt.pkts.set i k', rd := pt.rd.filter (!k'.contains ·.idx)
               stat := { pt.stat with rdExp := pt.stat.rdExp ++ ev.toList }, err },
     { frame with expected, cut := !whole, underrunOk, cov, lenOk := frameLenOk p c k.bad len })

/-- One column of a port's stream (D5 to D7), column `j` of its answer.
Outside a frame a column is idle or a start column. An idle column after the
gap g, with the next frame able to start, is extra (REQ-TOP-004 tracker). -/
def ptxColumnAt (p : Params) (c : PortCfg) (cycle q : Nat) (acc : TxPort × TxChecks)
    (jc : Nat × Column) : TxPort × TxChecks :=
  let (j, col) := jc
  let (pt, ck) := acc
  let d := pt.dec
  let canStart := pt.next?.any fun k => k.sendable.any (· < cycle)
  if !d.inFrame then
    if isIdleColumn col then
      let extra := d.need.all (· ≤ d.gap) && canStart
      ({ pt with dec := { d with gap := d.gap + 8 } },
       { ck with extraIdle := ck.extraIdle + extra.toNat })
    else if isStartColumn col then
      let need := d.need.getD 0
      let k := pt.next?
      let (prevS, prevTCol, prevTLane) := d.last.getD (0, 0, 0)
      let idle := (d.gap - (8 - prevTLane)) / 8
      let sc : TxStartCov :=
        { port := BitVec.ofNat portW q, speed := BitVec.ofNat speedW c.speed, dic := d.dic
          gap := d.gap, need, extraCols := if need ≤ d.gap then (d.gap - need) / 8 else 0
          cutThrough := k.any (·.len.isNone), latency := (k.map fun k => cycle - k.sopAt).getD 0
          dicSpeed := 4 * d.dic + c.speed
          cutThroughSpeed := 4 * (k.any (·.len.isNone)).toNat + c.speed
          sCol := j
          prevS, prevTCol, prevTLane, idleCols := if d.last.isSome then idle else 0
          gapST := if d.last.isSome then 1 + 128 * prevS + 4 * prevTCol + min idle 3 else 0
          gapLane := if d.last.isSome then 1 + 4 * prevTLane + min idle 3 else 0 }
      ({ pt with dec := { d with inFrame := true, frameRev := [], need := none, sAt := some j
                                 last := none } },
       { ck with gapOk := ck.gapOk && d.need.all (· ≤ d.gap), startOk := ck.startOk && canStart
                 starts := ck.starts + 1, startCov := ck.startCov ++ [sc] })
    else (pt, { ck with encodingOk := false })
  else
    match frameLanes d.frameRev col 0 with
    | (rev, none) => ({ pt with dec := { d with frameRev := rev } }, ck)
    | (_, some none) =>
        ({ pt with dec := { d with inFrame := false, frameRev := [], gap := 0, need := none
                                   sAt := none, last := none } },
         { ck with encodingOk := false })
    | (rev, some (some k)) =>
        let (pt, frame) := frameEnd p c q pt rev.reverse
        let (g, dic) := dicStep d.dic rev.length
        let sCol := d.sAt.getD p.OUT_N
        let frame := { frame with cov := { frame.cov with sCol, tCol := j, tLane := k
                                                          stCol := 1 + 32 * sCol + j
                                                          tPos := 1 + 8 * j + k } }
        ({ pt with dec := { gap := 8 - k, need := some g, dic, last := some (sCol, j, k) } },
         { ck with frames := ck.frames ++ [frame] })

/-- `ptxColumnAt` without the column's position (its coverage positions are
those of column 0); the verdicts are the same. -/
def ptxColumn (p : Params) (c : PortCfg) (cycle q : Nat) (acc : TxPort × TxChecks)
    (col : Column) : TxPort × TxChecks :=
  ptxColumnAt p c cycle q acc (0, col)

/-- Coverage: a frame that starts in the answer and does not end in it is the
answer's last start. -/
def markOpen (d : PtxDec) (ck : TxChecks) : TxChecks :=
  match d.inFrame, d.sAt, ck.startCov.getLast? with
  | true, some j, some sc =>
    { ck with startCov := ck.startCov.dropLast ++ [{ sc with openCol := 1 + j }] }
  | _, _, _ => ck

/-- Phase 2: an IF-PTX answer for a port not in reset (A8). -/
def answerPhase (p : Params) (cfg : List PortCfg) (cycle : Nat) (st : TxState)
    (answer : Option (Nat × List Column)) : TxState × TxChecks :=
  match answer with
  | none => (st, {})
  | some (q, cols) =>
    let c := cfgAt cfg q
    if p.MAX_PORTS ≤ q || c.rst then (st, {}) else
    let pt := st.ports.getD q {}
    let pt := { pt with dec := { pt.dec with sAt := none } }
    let (pt, ck) := ((List.range cols.length).zip cols).foldl (ptxColumnAt p c cycle q) (pt, {})
    ({ st with ports := st.ports.setIfInBounds q pt }, markOpen pt.dec ck)

/-! ## Step -/

/-- Phase 5, STAT-TX (spec <statistics>, <stat-tx-statistics-events-from-tx-pack-t>).
Per port, the write-side events are matched with the model's beat by beat, in
beat order (the events of one beat in any order), and the read-side events
with the model's packet by packet, in packet order; field by field
(`TxWrExp.agrees`, equality on the read side). Events are paired as both
arrive, so one may come any cycle before or after the model knows it; the two
sides and the ports are independent. Ports reset in the stretch are not
compared. Gives whether every pair so far agreed. -/
def txStatPhase (p : Params) (st : TxState) (events : List TxStatEvent) : TxState × Bool :=
  let st := events.foldl
    (fun st e => { st with ports := st.ports.modify e.port fun pt =>
      { pt with stat := { pt.stat with wrObs := pt.stat.wrObs ++ e.wr.toList
                                       rdObs := pt.stat.rdObs ++ e.rd.toList } } })
    st
  let (ports, ok) := (List.range p.MAX_PORTS).foldl
    (fun (acc : Array TxPort × Bool) q =>
      let (ports, ok) := acc
      let pt := ports.getD q {}
      let s := pt.stat
      let (wrExp, wrObs, ok1) := pairGroups TxWrExp.agrees s.wrExp s.wrObs
      let (rdExp, rdObs, ok2) := pairEvents (· == ·) s.rdExp s.rdObs
      (ports.setIfInBounds q { pt with stat := { wrExp, wrObs, rdExp, rdObs } },
       ok && (pt.hadReset || (ok1 && ok2))))
    (st.ports, true)
  ({ st with ports }, ok)

/-- At the end, no STAT-TX event missing or extra on either side
(spec <statistics>). -/
def TxPort.statsDone (pt : TxPort) : Bool :=
  pt.hadReset ||
    (pt.stat.wrExp.isEmpty && pt.stat.wrObs.isEmpty && pt.stat.rdExp.isEmpty &&
      pt.stat.rdObs.isEmpty)

/-- Phase 5, ERR-TX (spec <check-error-events>,
<err-tx-and-err-rx-error-events-to-csr-mo>). Per port, each write-side event
must be the next beat event D1 and D3 give, same codes, in beat order; they are
paired as both arrive, so an event may come any cycle after its beat. Each
read-side UERR event must be the port's next owed one (one per cycle, for the
first word in word order returned with ram_uerr, `returnPhase`) and carry its
addr, that word's row and bank (spec <errtx-uerr>), and may not come before
that word is returned. TXRD_ORDER is never expected,
since a legal mac_core never issues a read or skip REQ-RAM-003 forbids
(spec <errtx-txrd-order>). UNDERRUN is judged at the end (`TxPort.errsDone`):
when mac_core skips is not visible here. Ports reset in the stretch are not
compared. -/
def txErrPhase (p : Params) (st : TxState) (wr : List (Nat × List ErrTxCode))
    (rd : List (Nat × List ErrTxCode × Nat)) : TxState × Bool :=
  let st := wr.foldl
    (fun st (q, cs) => { st with ports := st.ports.modify q fun pt =>
      { pt with err := { pt.err with wrObs := pt.err.wrObs ++ [cs] } } })
    st
  let st := rd.foldl
    (fun st (q, cs, addr) => { st with ports := st.ports.modify q fun pt =>
      { pt with err := { pt.err with uerrObs := pt.err.uerrObs ++ if cs.contains .UERR then [addr] else []
                                     underrunObs := pt.err.underrunObs + (cs.contains .UNDERRUN).toNat } } })
    st
  let (ports, ok) := (List.range p.MAX_PORTS).foldl
    (fun (acc : Array TxPort × Bool) q =>
      let (ports, ok) := acc
      let pt := ports.getD q {}
      let e := pt.err
      let (wrExp, wrObs, agree) := pairEvents (· == ·) e.wrExp e.wrObs
      let (uerrExp, uerrObs, uerrAgree) := pairEvents (· == ·) e.uerrExp e.uerrObs
      (ports.setIfInBounds q { pt with err := { e with wrExp, wrObs, uerrExp, uerrObs } },
       ok && (pt.hadReset || (agree && uerrAgree && uerrObs.isEmpty))))
    (st.ports, true)
  ({ st with ports }, ok && rd.all fun (_, cs, _) => !cs.contains .TXRD_ORDER)

/-- At the end, none missing and none extra: every write-side event matched,
one UERR event per cycle with a word returned with ram_uerr, and exactly one
UNDERRUN event per cut frame (spec <errtx-underrun>, <errtx-uerr>). -/
def TxPort.errsDone (pt : TxPort) : Bool :=
  let e := pt.err
  pt.hadReset ||
    (e.wrExp.isEmpty && e.wrObs.isEmpty && e.uerrExp.isEmpty && e.uerrObs.isEmpty &&
      e.underrunObs == e.underrunExp)

/-- Phase 6, falling behind (REQ-TOP-005): the open packet of a port whose
frame could start at t0 falls behind when the client has delivered fewer than
W0 + 2k × c of its words, c counting the cycles since t0. With this cycle's
writes in, its words are those of the beats through the cycle before, which is
before its EOP beat since it is still open. A cycle counts unless txc_bp[q] is
1 in it or fell less than R cycles before it. -/
def TxPkt.behindStep (k : Nat) (exempt : Bool) (cycle : Nat) (pk : TxPkt) : TxPkt :=
  if pk.behind || !pk.sendable.any (· ≤ cycle) then pk
  else
    let behind := pk.bytes.length / 8 < pk.w0 + 2 * k * pk.counted
    { pk with behind, counted := pk.counted + (!exempt).toNat }

/-- D8, REQ-TOP-005: a cut packet, once closed, fell behind and was cut at
n < ceil(L / 8). Judged once. -/
def TxPkt.judge (k : TxPkt) : TxPkt × Bool :=
  match k.cut, k.len with
  | some n, some l =>
      if k.judged then (k, true) else ({ k with judged := true }, k.behind && n < wordsOf l)
  | _, _ => (k, true)

/-- Phase 6: each port's open packet is checked for falling behind, the
cycle's txc_bp sets the R cycles after it falls, and closed cut packets are
judged. -/
def behindPhase (p : Params) (cfg : List PortCfg) (cycle : Nat) (st : TxState) (bp : List Bool) :
    TxState × Bool :=
  let (ports, ok) := (List.range p.MAX_PORTS).foldl
    (fun (acc : Array TxPort × Bool) q =>
      let (ports, ok) := acc
      let c := cfgAt cfg q
      let pt := ports.getD q {}
      let b := bp.getD q false
      let exempt := b || pt.bpHold > 0
      let pkts :=
        if pt.isOpen then
          pt.pkts.dropLast ++
            (pt.pkts.getLast?.map (·.behindStep (2 ^ c.speed) exempt cycle)).toList
        else pt.pkts
      let judged := pkts.map (·.judge)
      (ports.setIfInBounds q { pt with pkts := judged.map (·.1)
                                       bpHold := if b then p.R else pt.bpHold - 1 },
       ok && judged.all (·.2)))
    (st.ports, true)
  ({ st with ports }, ok)

/-- A8 (spec <a8>) for one port at its cfg_port_en_tx change: "Software clears a
port's enable only after its traffic in that direction has stopped and
drained: cfg_port_en_tx once the client has stopped sending to the port, its
region is empty and its last frame has ended on IF-PTX ... So a port is never
disabled, or re-enabled, while a frame of its own is in flight. Abrupt stops
use cfg_port_rst." At the boundary, for a port not in reset, with the port's
state after the cycle's IF-PTX answer, reads and writes:

- cfg_port_en_tx falling: no client beat for the port in the cycle or still
  waiting for its writes, occupancy 0 (no word written and not yet read or
  skipped), every packet's frame ended on IF-PTX, and none in progress;
- cfg_port_en_tx rising: no frame of the port in progress on IF-PTX.

A change that breaks this is an environment failure; the model does not
define what follows it. -/
def txEnableOk (c : PortCfg) (beatHere : Bool) (pt : TxPort) : Bool :=
  c.rst || pt.enPrev == c.enTx ||
    (if c.enTx then !pt.dec.inFrame
     else !beatHere && pt.occupancy == 0 && pt.next?.isNone && !pt.dec.inFrame)

/-- Phase 7: cfg_port_rst empties the port and closes its context, keeping
the counts; a rising cfg_port_en_tx does too, restarting the port's word
numbering at its region's start (REQ-RAM-001), and zeroes DIC unless a frame is
in progress (spec <d6>, <req-top-016>). Packets sent and read are dropped. Each
enable change is judged against A8 (`txEnableOk`), given whether the cycle's
beat, or a beat still waiting for its writes, is for the port. -/
def txPortPhase (p : Params) (cfg : List PortCfg) (st : TxState) (beat : Option Beat) :
    TxState × Bool :=
  let (ports, ok) := (List.range p.MAX_PORTS).foldl
    (fun (acc : Array TxPort × Bool) q =>
      let (ports, ok) := acc
      let c := cfgAt cfg q
      let pt := ports.getD q {}
      let enOk := txEnableOk c (beat.any (·.port == q) || st.pending.any (·.beat.port == q)) pt
      let pt :=
        if c.rst then { hadReset := true, a2Broken := pt.a2Broken }
        else if c.enTx && !pt.enPrev then
          { pt with isOpen := false, skip := false, w := 0, r := 0, pkts := [], rd := []
                    dec := if pt.dec.inFrame then pt.dec else {} }
        else pt
      let pkts := pt.pkts.dropWhile fun k => k.frameDone && k.endIdx?.any (· ≤ pt.r)
      (ports.setIfInBounds q { pt with enPrev := c.enTx, pkts }, ok && enOk))
    (st.ports, true)
  ({ st with ports, inflight := st.inflight.filter fun f => !(cfgAt cfg f.port).rst
             pending := st.pending.filter fun pd => !(cfgAt cfg pd.beat.port).rst }, ok)

/-- A port's state once its beats still waiting for writes are written as D3
parses them (A2 measures a new beat against it). -/
def TxPort.ahead (p : Params) (c : PortCfg) (pend : List Pending) (pt : TxPort) : TxPort :=
  pend.foldl (fun pt pd => consumeBeat p c 0 pt pd) pt

/-- Phase 8: a beat of a port in 0..MAX_PORTS-1 not in reset waits for its
writes, with cfg_port_en_tx and cfg_max_pkt_bytes sampled with it. A2
(spec <a2>, <req-pck-007>): its words fit in the port's region less its one
segment of headroom (SEG_W words), beside the occupancy, counted with the
port's beats still waiting for writes; a beat that does not marks its port. A2
constrains the words a beat writes: a beat whose D3 parse writes no words
(a disabled port's beat, a runt, discarded segments) cannot overflow and is
not checked (spec <a2>, <req-pck-007>). The occupancy here is that entering the
next cycle, the earliest its writes can come, and it only falls until they
do, so under A2 every beat fits by `beatFits` when it is written. -/
def pendingOf (p : Params) (cfg : List PortCfg) (cycle : Nat) (st : TxState) (beat : Option Beat) :
    TxState × Bool :=
  match beat with
  | none => (st, true)
  | some b =>
    let c := cfgAt cfg b.port
    if p.MAX_PORTS ≤ b.port || c.rst then (st, true) else
    let pd : Pending := { beat := b, en := c.enTx, maxLen := c.maxLen, beatAt := cycle }
    let pt := (st.ports.getD b.port {}).ahead p c (st.pending.filter (·.beat.port == b.port))
    let nw := (beatWrites p c pt (d3Beat pt pd).pieces).length
    let fits := nw == 0 || pt.occupancy + nw + p.SEG_W ≤ c.regionWords p
    let ports := if fits then st.ports else st.ports.modify b.port ({ · with a2Broken := true })
    ({ st with pending := st.pending ++ [pd], ports }, fits)

/-- D1 to D10 for one cycle. -/
def txStep (p : Params) (cfg : List PortCfg) (st : TxState) (i : TxIn) : TxStep :=
  let st0 := st
  let (st, ramOk) := returnPhase p i.cycle st i.rdata i.ruerr
  let (st, ck) := answerPhase p cfg i.cycle st i.answer
  let (st, readOk) := readPhase p cfg i.cycle st i.reads
  let (st, writeOk, overflowOk) := writePhase p cfg i.cycle st0 st i.writes
  let (st, statMatch) := txStatPhase p st i.stat
  let (st, errMatch) := txErrPhase p st i.errwEvents i.errrEvents
  let (st, behindOk) := behindPhase p cfg i.cycle st i.bp
  let (st, enableOk) := txPortPhase p cfg st i.beat
  let (st, a2Ok) := pendingOf p cfg i.cycle st i.beat
  { next := st
    checks := { ck with readOk, readOnePort := readsOnePort p cfg i.reads, writeOk, overflowOk
                        behindOk, a2Ok, enableOk
                        ramAsWritten := ramOk, statOk := i.statOk, statMatch, errOk := i.errOk
                        errMatch } }

/-! ## Decoding the signals -/

/-- IF-RAM writes as bank, row and data. -/
def ramWrites (p : Params) (we : BitVec p.IN_W) (addr : Vector (BitVec p.AW) p.IN_W)
    (data : Vector (BitVec 64) p.IN_W) : List (Nat × Nat × BitVec 64) :=
  (List.range p.IN_W).filterMap fun b =>
    if we.getLsbD b then some (b, (lane addr b).toNat, lane data b) else none

/-- IF-RAM reads as bank and row. -/
def ramReads (p : Params) (re : BitVec p.IN_W) (addr : Vector (BitVec p.AW) p.IN_W) :
    List (Nat × Nat) :=
  (List.range p.IN_W).filterMap fun b => if re.getLsbD b then some (b, (lane addr b).toNat) else none

/-- STAT-TX events as their fields (spec
<stat-tx-statistics-events-from-tx-pack-t>), and whether each names a port in
0..MAX_PORTS-1 and a defined kind. -/
def txStatOf (p : Params)
    (wVld : BitVec statTxWrLanes) (wPort : Vector (BitVec portW) statTxWrLanes)
    (wKind : Vector (BitVec 3) statTxWrLanes) (wLen : Vector (BitVec lenW) statTxWrLanes)
    (wMc wBc : BitVec statTxWrLanes)
    (rVld : BitVec statTxRdLanes) (rPort : Vector (BitVec portW) statTxRdLanes)
    (rKind : Vector (BitVec 2) statTxRdLanes) (rLen : Vector (BitVec lenW) statTxRdLanes)
    (rMc rBc : BitVec statTxRdLanes) : List TxStatEvent × Bool :=
  let wr := (List.range statTxWrLanes).filterMap fun i =>
    if wVld.getLsbD i then
      some ((lane wPort i).toNat, (TxWrKind.ofCode? (lane wKind i)).map fun k =>
        ({ wr := some { kind := k, len := (lane wLen i).toNat, mc := wMc.getLsbD i
                        bc := wBc.getLsbD i } } : TxStatEvent))
    else none
  let rd := (List.range statTxRdLanes).filterMap fun i =>
    if rVld.getLsbD i then
      some ((lane rPort i).toNat, (TxRdKind.ofCode? (lane rKind i)).map fun k =>
        ({ rd := some { kind := k, len := (lane rLen i).toNat, mc := rMc.getLsbD i
                        bc := rBc.getLsbD i } } : TxStatEvent))
    else none
  let all := wr ++ rd
  (all.filterMap fun (q, e) => e.map ({ · with port := q }),
   all.all fun (q, e) => q < p.MAX_PORTS && e.isSome)

/-- ERR-TX events with a code, write side and read side (the read side with its
err_txr_addr), and whether every valid lane is legal: a port in
0..MAX_PORTS-1; write-side codes on the write side; on the read side one
read-side code per event, at most 1 UERR event (the first word in word order
returned with ram_uerr), 1 for the skip command (UNDERRUN or TXRD_ORDER) and
1 for the read command (TXRD_ORDER) per cycle, so at most 3
(spec <err-tx-and-err-rx-error-events-to-csr-mo>). -/
def txErrOf (p : Params) (wVld : Bool) (wPort : BitVec portW) (wCode : BitVec errTxW)
    (rVld : BitVec errTxRdLanes) (rPort : Vector (BitVec portW) errTxRdLanes)
    (rCode : Vector (BitVec errTxW) errTxRdLanes)
    (rAddr : Vector (BitVec (p.AW + p.BANK_W)) errTxRdLanes) :
    List (Nat × List ErrTxCode) × List (Nat × List ErrTxCode × Nat) × Bool :=
  let wr := if wVld then [(wPort.toNat, errTxCodesOf wCode)] else []
  let rd := (List.range errTxRdLanes).filterMap fun i =>
    if rVld.getLsbD i then
      some ((lane rPort i).toNat, errTxCodesOf (lane rCode i), (lane rAddr i).toNat)
    else none
  let count := fun (c : ErrTxCode) => rd.countP (·.2.1 == [c])
  let ok := (wr.map (·.1) ++ rd.map (·.1)).all (· < p.MAX_PORTS) && wr.all (·.2.all (·.isWrite)) &&
    rd.all (fun (_, cs, _) => cs.length ≤ 1 && cs.all (!·.isWrite)) &&
    count .UERR ≤ 1 && count .UNDERRUN ≤ 1 && count .TXRD_ORDER ≤ 2 &&
    count .UNDERRUN + count .TXRD_ORDER ≤ 2
  (wr.filter (!·.2.isEmpty), rd.filter (!·.2.1.isEmpty), ok)

/-! ## Input assumption A1 -/

/-- A1 on one beat: a port in 0..MAX_PORTS-1, no fcs_ctrl RESERVED on an EOP
segment, segments of at most 2 packets, and a packet still open at the end of
the beat has at least 64 bytes if it started in it. Contiguity is not assumed:
D1 defines BEAT_RULE. -/
def Beat.a1Ok (p : Params) (b : Beat) : Bool :=
  let rev := b.segs.reverse
  let tail := rev.takeWhile (!·.sop) ++ (rev.dropWhile (!·.sop)).take 1
  let packets := b.segs.countP (·.sop) + (if b.segs.head?.any (!·.sop) then 1 else 0)
  b.port < p.MAX_PORTS &&
    b.segs.all (fun s => !s.eop || s.fcs != .RESERVED) &&
    packets ≤ 2 &&
    (!rev.any (·.sop) || tail.any (·.eop) || 64 ≤ (tail.map (·.bytes.length)).sum)

/-! ## Coverage -/

/-- The `txBeat` event: the cycle's IF-TXC beat. -/
def txBeatCov (p : Params) (cfg : List PortCfg) (i : TxIn) : Option BeatCov :=
  i.beat.map fun b =>
    { port := BitVec.ofNat portW b.port, speed := BitVec.ofNat speedW (cfgAt cfg b.port).speed
      segs := b.segs.length, sops := b.segs.countP (·.sop), eops := b.segs.countP (·.eop)
      sopSeg := (b.segs.findIdx? (·.sop)).getD p.NUM_SEG }

/-- The `txEop` events: the beat's EOP segments in wire order. -/
def txEopCovs (p : Params) (i : TxIn) : List EopCov :=
  match i.beat with
  | none => []
  | some b =>
    let eops := ((List.range b.segs.length).zip b.segs).filter (·.2.eop)
    let sops := b.segs.map (·.sop)
    let ends := b.segs.map (·.eop)
    eops.map fun (ws, s) =>
      { eopCov p.segBytes ws s.bytes.length eops.length (sopOfEop sops ends ws) with
        port := BitVec.ofNat portW b.port, fcs := s.fcs.code }

/-- The `ptxAnswer` event: frame starts x frame ends in the cycle's IF-PTX
answer (spec <scenario-cards-and-stimulus-p19>), for a port in range. -/
def ptxAnswerCov (p : Params) (cfg : List PortCfg) (i : TxIn) (r : TxStep) : Option PtxAnswerCov :=
  i.answer.bind fun (q, _) =>
    if p.MAX_PORTS ≤ q then none else
    let s := r.checks.starts
    let e := r.checks.frames.length
    some { port := BitVec.ofNat portW q, speed := BitVec.ofNat speedW (cfgAt cfg q).speed
           starts := s, ends := e, startsEnds := 1 + 4 * min s 3 + min e 3 }

/-- Where a port's IF-PTX stream is at a slot (`PtxSkipCov.pos`), from its
state before the slot's cycle. -/
def streamPos (p : Params) (cycle : Nat) (pt : TxPort) : Nat :=
  let d := pt.dec
  if d.inFrame then
    match pt.next?.bind (·.len) with
    | some l => if l + 1 ≤ d.frameRev.length + wordBytes * p.OUT_N then 5 else 4
    | none => 4
  else if !d.need.all (· ≤ d.gap) then 2
  else match pt.next? with
    | none => 0
    | some k => if k.sendable.any (· < cycle) then 3 else 1

/-- The `ptxSkip` event at cycle `cycle`: `now` is the PCS TX request
PCS_RTN_DLY cycles before, `prev` the one MAX_PORTS cycles before that. Port q
requested then but not now, enabled in TX and not in reset: its slot was
skipped (D10, REQ-TOP-017). -/
def ptxSkipOf (p : Params) (cfg : List PortCfg) (cycle : Nat) (st : TxState)
    (now prev : Option (Bool × BitVec portW)) : Option PtxSkipCov :=
  match prev, now with
  | some (true, q), some (v, q') =>
    let c := cfgAt cfg q.toNat
    if !(v && q' == q) && q.toNat < p.MAX_PORTS && c.enTx && !c.rst then
      some { port := q, speed := BitVec.ofNat speedW c.speed
             pos := streamPos p cycle (st.ports.getD q.toNat {}) }
    else none
  | _, _ => none

/-! ## Waveform rendering

As for `RxStep`: the `txStep` row shows only the cycle's checks; the next state
is the `tx` state row. -/

section
/-- Coverage codes in the checks show as numbers. -/
local instance txCovBitVecJson {n : Nat} : Lean.ToJson (BitVec n) := ⟨fun v => Lean.toJson v.toNat⟩

deriving instance Lean.ToJson for TxFrameCov, TxStartCov, PtxFrame, TxChecks
end

instance (priority := high) : Lean.ToJson TxStep :=
  ⟨fun s => Lean.Json.mkObj [("checks", Lean.toJson s.checks)]⟩

end mac_top_pack_unpack_pilot.spec.formal
