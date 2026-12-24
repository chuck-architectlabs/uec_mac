import mac_top_pack_unpack_pilot.spec.formal.Spec.Types
import eth_mac_crc_pilot.spec.formal.Spec.Reference

/-!
# Pilot B: bytes, words, columns and counters

Encodings shared by the TX and RX models: words in internal order, client
beats in client order (D1, D16), PCS columns (D5, D11), the FCS field (D4) and
the STAT event helpers (spec <statistics>). crc32 is Pilot A's.
-/

namespace mac_top_pack_unpack_pilot.spec.formal

open eth_mac_crc_pilot.spec.formal (crc32)

/-! ## Words -/

/-- A word's bytes in internal order: byte 0 is bits 63:56. -/
def bytesOfWord (w : BitVec 64) : Bytes :=
  (List.range wordBytes).map fun j => w.extractLsb' (8 * (7 - j)) 8

/-- The word holding up to 8 bytes in internal order, zero after the last
(REQ-RAM-002). -/
def wordOfBytes (bs : Bytes) : BitVec 64 :=
  (List.range wordBytes).foldl
    (fun acc j => acc ||| ((bs.getD j 0).setWidth 64 <<< (8 * (7 - j)))) 0

/-- ceil(n / 8): the words of n bytes. -/
def wordsOf (n : Nat) : Nat := (n + 7) / 8

/-- Bytes packed into words, the last one zero-padded (REQ-RAM-002). -/
def chunkWords (bs : Bytes) : List (BitVec 64) :=
  (List.range (wordsOf bs.length)).map fun i => wordOfBytes ((bs.drop (8 * i)).take 8)

/-- A 32-bit value as 4 bytes, least significant first (D4). -/
def fcsBytes (v : BitVec 32) : Bytes :=
  (List.range 4).map fun j => v.extractLsb' (8 * j) 8

/-- Sample a vector lane, 0 outside it. -/
def lane {α : Type} [Inhabited α] {n : Nat} (v : Vector α n) (i : Nat) : α :=
  v.toArray.getD i default

/-- A coded pin's lanes by name, for display: `decode` of lane i where `on`
has bit i set, none elsewhere. -/
def namedLanes {α β : Type} [Inhabited α] {n : Nat} (on : BitVec n) (v : Vector α n)
    (decode : α → Option β) : List (Option β) :=
  (List.range n).map fun i => if on.getLsbD i then decode (lane v i) else none

/-! ## Addresses -/

/-- A MAC address from its 6 bytes, byte 0 in bits 47:40. -/
def macOfBytes (bs : Bytes) : BitVec 48 :=
  (List.range 6).foldl
    (fun acc j => acc ||| ((bs.getD j 0).setWidth 48 <<< (8 * (5 - j)))) 0

/-- Bit 0 of byte 0 of a MAC address in bits 47:40. -/
def isGroupMac (a : BitVec 48) : Bool := a.getLsbD 40

def isBroadcast (bs : Bytes) : Bool := bs.length ≥ 6 && macOfBytes bs == BitVec.allOnes 48

/-- A group DA other than broadcast. -/
def isMulticast (bs : Bytes) : Bool :=
  bs.length ≥ 6 && isGroupMac (macOfBytes bs) && !isBroadcast bs

/-! ## Client beats (D1, D16) -/

/-- The beat's bytes in wire order: the client buses use internal order
(CLIENT_ORDER = MSB_FIRST, fixed in Pilot B; spec <conv-client-order>,
<conv-internal-order>), word IN_W-1 first, no byte reversal. -/
def beatBytes (p : Params) (data : Vector (BitVec 64) p.IN_W) : Bytes :=
  (List.range p.IN_W).reverse.flatMap fun w => bytesOfWord (lane data w)

/-- The physical segment, whose control bits a bus carries at index s, that is
the ws-th in wire order: segment NUM_SEG-1 is first (spec <d1>,
<conv-internal-order>). -/
def physSeg (p : Params) (ws : Nat) : Nat := p.NUM_SEG - 1 - ws

/-- The valid segments of a beat in wire order, as physical index and its
8 × SEG_W bytes, keeping only those contiguous from the first wire segment;
and whether a valid segment followed an invalid one (BEAT_RULE). -/
def wireSegs (p : Params) (vld : BitVec p.NUM_SEG) (bytes : Bytes) :
    List (Nat × Bytes) × Bool :=
  let n := wordBytes * p.SEG_W
  let (segs, _, rule) := (List.range p.NUM_SEG).foldl
    (fun (acc : List (Nat × Bytes) × Bool × Bool) ws =>
      let (segs, gap, rule) := acc
      let s := physSeg p ws
      if vld.getLsbD s then
        if gap then (segs, gap, true) else (segs ++ [(s, (bytes.drop (ws * n)).take n)], gap, rule)
      else (segs, true, rule))
    ([], false, false)
  (segs, rule)

/-- D1, D2: an IF-TXC beat as its port and valid segments. -/
def beatOf (p : Params) (port : BitVec portW) (vld sop eop : BitVec p.NUM_SEG)
    (eopBytes : Vector (BitVec p.EOP_BYTES_W) p.NUM_SEG) (fcs : Vector (BitVec 2) p.NUM_SEG)
    (data : Vector (BitVec 64) p.IN_W) : Beat :=
  let (segs, rule) := wireSegs p vld (beatBytes p data)
  { port := port.toNat
    segs := segs.map fun (s, bs) =>
      let e := eop.getLsbD s
      { sop := sop.getLsbD s, eop := e
        bytes := if e then bs.take ((lane eopBytes s).toNat + 1) else bs
        fcs := FcsCtrl.ofCode (lane fcs s) }
    beatRule := rule }

/-- D16: an IF-RXC beat's valid segments in wire order, and whether they are
contiguous from the first wire segment. -/
def rxSegsOf (p : Params) (vld sop eop err : BitVec p.NUM_SEG)
    (eopBytes : Vector (BitVec p.EOP_BYTES_W) p.NUM_SEG)
    (cause : Vector (BitVec causeW) p.NUM_SEG) (data : Vector (BitVec 64) p.IN_W) :
    List RxSeg × Bool :=
  let (segs, rule) := wireSegs p vld (beatBytes p data)
  (segs.map fun (s, bs) =>
    let e := eop.getLsbD s
    { sop := sop.getLsbD s, eop := e
      bytes := if e then bs.take ((lane eopBytes s).toNat + 1) else bs
      err := e && err.getLsbD s
      cause := if e then causesOf (lane cause s) else [] },
   !rule)

/-! ## PCS columns (D5, D11, D12) -/

namespace Code
def start : BitVec 8 := 0xFB
def term : BitVec 8 := 0xFD
def idle : BitVec 8 := 0x07
def error : BitVec 8 := 0xFE
def seq : BitVec 8 := 0x9C
/-- LPI, reserved. -/
def lpi : BitVec 8 := 0x06
def preamble : BitVec 8 := 0x55
def sfd : BitVec 8 := 0xD5
end Code

/-- The columns of one core bus cycle in stream order, column OUT_N-1 first,
each lane 0 first. -/
def columnsOf (p : Params) (d : Vector (BitVec 64) p.OUT_N) (c : Vector (BitVec 8) p.OUT_N) :
    List Column :=
  (List.range p.OUT_N).reverse.map fun w =>
    (List.range wordBytes).map fun k =>
      { ctrl := (lane c w).getLsbD k, byte := (lane d w).extractLsb' (8 * k) 8 }

/-- A core bus cycle's port and columns, if it is valid (IF-PTX answer or
IF-PRX cycle; spec <conv-core-bus>, <d10>, <d11>). -/
def cycleCols (p : Params) (vld : Bool) (port : BitVec portW) (d : Vector (BitVec 64) p.OUT_N)
    (c : Vector (BitVec 8) p.OUT_N) : Option (Nat × List Column) :=
  if vld then some (port.toNat, columnsOf p d c) else none

/-- A byte as 0xHH. -/
def hexByte (b : BitVec 8) : String :=
  let d := (Nat.toDigits 16 b.toNat).map Char.toUpper
  "0x" ++ String.ofList (if d.length < 2 then '0' :: d else d)

/-- Waveforms show a byte string as its length and hex bytes, `64 B: 02 00
5E ..`, three characters a byte instead of a bit vector each. -/
instance (priority := high) : Lean.ToJson Bytes :=
  ⟨fun bs => .str (s!"{bs.length} B: " ++ " ".intercalate (bs.map fun b => ((hexByte b).drop 2).toString))⟩

/-- A lane's kind as the spec writes it: /S/, /T/, /I/, /E/, /Q/ or /LI/
for a control code, `reserved` for any other control code, /D/ for a data byte. -/
def Lane.mnemonic (l : Lane) : String :=
  if !l.ctrl then "/D/"
  else if l.byte == Code.start then "/S/"
  else if l.byte == Code.term then "/T/"
  else if l.byte == Code.idle then "/I/"
  else if l.byte == Code.error then "/E/"
  else if l.byte == Code.seq then "/Q/"
  else if l.byte == Code.lpi then "/LI/"
  else "reserved"

/-- Waveforms show a lane as its byte and kind: `0xFB (/S/)`, `0x55 (/D/)`.
High priority so it wins over the instance the example driver derives. -/
instance (priority := high) : Lean.ToJson Lane :=
  ⟨fun l => .str s!"{hexByte l.byte} ({l.mnemonic})"⟩

def Lane.isCtl (l : Lane) (code : BitVec 8) : Bool := l.ctrl && l.byte == code

def Lane.isData (l : Lane) (b : BitVec 8) : Bool := !l.ctrl && l.byte == b

/-- 8 × /I/. -/
def isIdleColumn (col : Column) : Bool := col.length == 8 && col.all (·.isCtl Code.idle)

/-- D5 start column: /S/ in lane 0, 0x55 in lanes 1 to 6, the SFD in lane 7. -/
def isStartColumn (col : Column) : Bool :=
  match col with
  | l0 :: rest =>
      l0.isCtl Code.start && rest.length == 7 &&
        (rest.take 6).all (·.isData Code.preamble) && (rest.drop 6).all (·.isData Code.sfd)
  | [] => false

/-- D6: after a frame of L bytes with DIC `dic`, the gap g and the new DIC
(spec <d6>). -/
def dicStep (dic len : Nat) : Nat × Nat :=
  let s := (len + 12) % 8
  if dic + s ≤ 7 then (12 - s, dic + s) else (20 - s, dic + s - 8)

/-! ## Waveform debug rows (display only; spec <d5>, <d1>, <d16>)

Standalone decoders of the boundary pins. No clause reads them. -/

/-- A byte's two hex digits, upper case. -/
def hex2 (b : BitVec 8) : String := ((hexByte b).drop 2).toString

/-- One column's token (spec <d5>): S (/S/ in lane 0), I (8 × /I/), D (8 data
bytes), O (0x9C in lane 0), Tk / Ek (/T/ or /E/ in lane k, the first control
lane), ?xx (any other control code xx, in its first control lane). -/
def colToken (col : Column) : String :=
  match col.head? with
  | none => "?"
  | some l0 =>
    if l0.isCtl Code.start then "S"
    else if isIdleColumn col then "I"
    else if l0.isCtl Code.seq then "O"
    else match col.findIdx? (·.ctrl) with
      | none => "D"
      | some k =>
        let l := col.getD k default
        if l.byte == Code.term then s!"T{k}"
        else if l.byte == Code.error then s!"E{k}"
        else s!"?{hex2 l.byte}"

/-- A cycle's columns as tokens in time order, or "invalid" with no valid
cycle (`ptxCols`, `prxCols`). -/
def colsRow (cols : Option (List Column)) : String :=
  match cols with
  | some cs => " ".intercalate (cs.map colToken)
  | none => "invalid"

/-- One port's debug frame decoder over a cycle's columns: from the bytes of
the frame in progress (none outside a frame), the bytes after the cycle and
the tokens `p<q> S@<col>` (an /S/ column starts a frame) and `p<q> L=<L>@<col>`
(a control code other than /E/ ends it after L bytes; /E/ counts as a byte as
D12 counts it). -/
def frameTokens (q : Nat) : Option Nat → List (Nat × Column) → Option Nat × List String
  | st, [] => (st, [])
  | st, (j, col) :: rest =>
    let (st', toks) : Option Nat × List String :=
      match st with
      | none =>
        if col.head?.any (·.isCtl Code.start) then (some 0, [s!"p{q} S@{j}"]) else (none, [])
      | some n =>
        match col.findIdx? (fun l => l.ctrl && l.byte != Code.error) with
        | some k => (none, [s!"p{q} L={n + k}@{j}"])
        | none => (some (n + col.length), [])
    let (st'', more) := frameTokens q st' rest
    (st'', toks ++ more)

/-- The debug frame decoder for one interface: the per-port state after the
cycle's columns of port q, and the row's text. Ports outside the state's range
show no tokens. -/
def framesStep (st : Array (Option Nat)) (cyc : Option (Nat × List Column)) :
    Array (Option Nat) × String :=
  match cyc with
  | none => (st, "")
  | some (q, cols) =>
    if st.size ≤ q then (st, "") else
    let (s', toks) := frameTokens q (st.getD q none) ((List.range cols.length).zip cols)
    (st.setIfInBounds q s', ", ".intercalate toks)

/-- The debug state after a cycle's IF-PTX answer and IF-PRX cycle. -/
def DbgState.step (st : DbgState) (ptx prx : Option (Nat × List Column)) : DbgState :=
  { ptx := (framesStep st.ptx ptx).1, prx := (framesStep st.prx prx).1 }

def DbgState.init (p : Params) : DbgState :=
  { ptx := Array.replicate p.MAX_PORTS none, prx := Array.replicate p.MAX_PORTS none }

/-- One client segment's token (spec <d2>, <d16>): S, M, E<n>, SE<n>, or -- for
an invalid segment; `fcs` is the fcs_ctrl letter after an EOP segment. -/
def segToken (vld sop eop : Bool) (n : Nat) (fcs : String) : String :=
  if !vld then "--"
  else if sop && eop then s!"SE{n}{fcs}"
  else if sop then "S"
  else if eop then s!"E{n}{fcs}"
  else "M"

/-- fcs_ctrl's letter: G, P, C, or R for the reserved code (spec <sig-txc-fcs-ctrl>). -/
def FcsCtrl.letter : FcsCtrl → String
  | .GENERATE => "G"
  | .PASS => "P"
  | .CORRUPT => "C"
  | .RESERVED => "R"

/-- A client beat's segments in wire order as tokens (`txcSegs`, `rxcSegs`);
"" with no beat. `fcs` is txc_fcs_ctrl on IF-TXC, none on IF-RXC. -/
def segsRow (p : Params) (vld : Bool) (segVld sop eop : BitVec p.NUM_SEG)
    (eopBytes : Vector (BitVec p.EOP_BYTES_W) p.NUM_SEG)
    (fcs : Option (Vector (BitVec 2) p.NUM_SEG)) : String :=
  if !vld then "" else
  " ".intercalate ((List.range p.NUM_SEG).map fun ws =>
    let s := physSeg p ws
    let e := eop.getLsbD s
    segToken (segVld.getLsbD s) (sop.getLsbD s) e ((lane eopBytes s).toNat + 1)
      (if e then (fcs.map fun f => (FcsCtrl.ofCode (lane f s)).letter).getD "" else ""))

/-! ## ERR-TX addr -/

/-- The addr of an ERR-TX UERR event for the word in `row` and `bank`
(spec <err-tx-and-err-rx-error-events-to-csr-mo>, <req-ram-001>): {row, bank},
the bank in the low BANK_W bits. -/
def uerrAddr (p : Params) (row bank : Nat) : Nat := row * 2 ^ p.BANK_W + bank

/-! ## Coverage classes -/

/-- DA class of a frame's bytes: 0 unicast, 1 multicast, 2 broadcast. -/
def daClass (bs : Bytes) : Nat :=
  if isBroadcast bs then 2 else if isMulticast bs then 1 else 0

/-- Build matrix sizes tied to the segment of 8 SEG_W bytes: 1, 2, 3 for
8 SEG_W m - 1, 8 SEG_W m and 8 SEG_W m + 1 with the smallest m such that
8 SEG_W m - 1 >= 64; 4, 5, 6 with the next m; 0 for any other length. -/
def segSizeCode (p : Params) (len : Nat) : Nat :=
  let sb := wordBytes * p.SEG_W
  let m1 := (65 + sb - 1) / sb
  let code := fun (m : Nat) (base : Nat) =>
    if len + 1 == sb * m then base + 1 else if len == sb * m then base + 2
    else if len == sb * m + 1 then base + 3 else 0
  let a := code m1 0
  if a != 0 then a else code (m1 + 1) 3

/-- Where an EOP segment's FCS field lies: 0 in one word, 1 across two words
of the beat, 2 across two beats. `m` is the segment's valid bytes and `ws`
its wire position. -/
def fcsSplitOf (m ws : Nat) : Nat :=
  if m < 4 then (if ws == 0 then 2 else 1)
  else if m % 8 == 1 || m % 8 == 2 || m % 8 == 3 then 1 else 0

/-- The wire segment of the SOP of the packet whose EOP is in segment `e` of
a beat with SOP flags `sop` and EOP flags `eop` (wire order): the last SOP at
or before `e` with no EOP between it and `e`; `none` if the packet started in
an earlier beat. -/
def sopOfEop (sop eop : List Bool) (e : Nat) : Option Nat :=
  ((List.range (e + 1)).reverse.find? fun s =>
    sop.getD s false || (s < e && eop.getD s false)).bind fun s =>
      if sop.getD s false && !(s < e && eop.getD s false) then some s else none

/-- `EopCov.sopSeg` of a packet that started in an earlier beat (above every
segment index). -/
def sopEarlier : Nat := 8

/-- `EopCov` of an EOP segment at wire position `ws` with `m` valid bytes, in a
beat of `ends` EOP segments whose packet's SOP is at `sop?` (`none`: an earlier
beat); `segB` is 8 × SEG_W, so the segment is full when m = segB
(spec <scenario-cards-and-stimulus-p19>). -/
def eopCov (segB ws m ends : Nat) (sop? : Option Nat) : EopCov :=
  let sopSeg := sop?.getD sopEarlier
  let full := m == segB
  { eopBytes := m - 1, ends, wireSeg := ws, fcsSplit := fcsSplitOf m ws
    splitEnds := 2 * fcsSplitOf m ws + ends - 1, sopSeg, full
    sopEop := 32 * sopSeg + 4 * ws + 2 * (ends - 1) + full.toNat }

/-! ## Statistics events (spec <statistics>) -/

/-- The DA class bits mc and bc of a packet's bytes (spec
<stat-tx-statistics-events-from-tx-pack-t>, <stat-rx-statistics-events-from-rx-unpack>). -/
def daBits (bs : Bytes) : Bool × Bool := (isMulticast bs, isBroadcast bs)

/-- A write-side STAT-TX event on the pins agrees with the model's: same kind,
and the same len, mc and bc where the model defines them. -/
def TxWrExp.agrees (e : TxWrExp) (o : TxWrEv) : Bool :=
  e.kind == o.kind && e.len.all (· == o.len) && e.da.all (· == (o.mc, o.bc))

/-- A STAT-RX event on the pins agrees with the model's, field by field; oor
only with LEN. -/
def RxStatExp.agrees (e : RxStatExp) (o : RxStatEv) : Bool :=
  e.drop == o.drop && e.len == o.len && e.mc == o.mc && e.bc == o.bc && e.ctl == o.ctl &&
    e.cause == o.cause && e.oor.all (· == o.oor)

/-- Pair a port's expected events, grouped (the events of one group may come in
any order), with its observed ones, oldest first, as far as both go. Each
observed event is taken by the first event of the oldest group it agrees
with; one that agrees with none is a mismatch and takes the group's first
event. Gives what is left of each and whether every pair agreed. -/
def pairGroups {α β : Type} (agree : α → β → Bool) :
    List (List α) → List β → List (List α) × List β × Bool
  | gs, [] => (gs, [], true)
  | [], os => ([], os, true)
  | g :: gs, o :: os =>
    let (i, ok) := match g.findIdx? (agree · o) with
      | some i => (i, true)
      | none => (0, false)
    let g' := g.eraseIdx i
    let (gs', os', ok') := pairGroups agree (if g'.isEmpty then gs else g' :: gs) os
    (gs', os', ok && ok')

/-! ## Configuration -/

/-- Port q's configuration, the reset values outside 0..MAX_PORTS-1. -/
def cfgAt (cfg : List PortCfg) (q : Nat) : PortCfg := cfg.getD q {}

/-- D7: the words, beyond the packet's first beat, that must be written before
its frame may start: cfg_stream_thres segments of SEG_W words. -/
def PortCfg.startWords (p : Params) (c : PortCfg) : Nat := c.thres * p.SEG_W

/-- D8: the fewest words a cut frame sends, max(8, cfg_stream_thres × SEG_W). -/
def PortCfg.cutMin (p : Params) (c : PortCfg) : Nat := max 8 (c.thres * p.SEG_W)

/-- Words in the port's TX buffer region. -/
def PortCfg.regionWords (p : Params) (c : PortCfg) : Nat := c.size * p.IN_W

/-- Id i belongs to a port of the port map, one whose ids q..q+k-1 hold it,
whatever its enables (spec <conv-port-map>, <a4>, <a5>, <sig-prx-port>):
only an id outside the map owns no calendar slot. -/
def idUsed (p : Params) (cfg : List PortCfg) (i : Nat) : Bool :=
  (List.range p.MAX_PORTS).any fun q =>
    let c := cfgAt cfg q
    c.inMap && q ≤ i && i < q + 2 ^ c.speed

/-! ## Error and statistics events (spec <check-error-events>, <statistics>) -/

/-- Pair a port's expected events with its observed ones, oldest first, as
far as both go. Gives what is left of each and whether every pair agreed. -/
def pairEvents {α β : Type} (agree : α → β → Bool) : List α → List β → List α × List β × Bool
  | e :: es, o :: os =>
    let (es', os', ok) := pairEvents agree es os
    (es', os', agree e o && ok)
  | es, os => (es, os, true)

/-! ## Traces -/

/-- A trace's value at a cycle, if the cycle is observed. -/
def traceAt? {N : Nat} {α : Type} (t : Temporal.Trace N α) (i : Nat) : Option α :=
  if h : i < N then some (t ⟨i, h⟩) else none

end mac_top_pack_unpack_pilot.spec.formal
