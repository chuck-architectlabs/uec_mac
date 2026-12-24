import mac_top_pack_unpack_pilot.spec.formal.Spec.Bytes

/-!
# Pilot B: RX model (D11 to D16)

One step per cycle over all ports. The phases, in order:

1. A rising cfg_port_en_rx sets in_frame = 0 (spec <d12>) and restarts the
   port's A5 bucket, as a speed change does.
2. The IF-PRX columns of the cycle are decoded (spec <d11>, <d12>). A frame that
   ends is delineated (<d13>) and given its causes (<d14>); a delivered one
   joins D_p (<d15>). Each frame gives its STAT-RX event, or counts in the
   cycle's STAT-RXD record, and its ERR-RX event. An invalid cycle must find
   its port between frames (<a5>).
3. A5 rate (<a5>): each frame that ended in the cycle is judged against the
   rate rule over the windows of the port's slots that end with it (`a5Next`).
4. The cycle joins the history of IF-PRX cycles as a slot of its port (<d16>).
5. The IF-RXC beat of the cycle is checked against D_p (<req-top-008>,
   <req-top-010>), and each RX pipeline delay D still alive is judged on it:
   rxc_port is prx_port of D cycles before (<sig-rxc-port>, <req-top-015>); the
   beat, paired with that IF-PRX cycle, carries no byte its port had not
   received by then (<d16>); after it every
   segment of the paired slot's port due by that slot is on IF-RXC
   (<req-top-018>). A delay that fails dies; a clause fails on the cycle the
   last delay dies by it.
6. STAT-RX events, STAT-RXD records and ERR-RX events are matched against the
   model's (<statistics>, <check-error-events>).
7. cfg_port_rst empties the port and sets in_frame = 0 (<cfg-port-rst>,
   <req-top-016>); nothing is owed for the port's pending slots (<a8>).

Each cfg_port_en_rx change is judged against A8 (`rxEnableOk`).

D16 is bounds only (spec <d16>): which of a port's bytes a beat carries is
the design's choice within REQ-TOP-010 and REQ-TOP-018, and the delay D is the
design's, so the model checks only those bounds at the boundary: a beat
carries no byte that arrived in a later IF-PRX cycle of the port than its own
(D16), every segment is out by the port's beat for the second of its slots
after the IF-PRX cycle holding its last byte (<req-top-018>), and the client
beat rules with a packet open at the end of a beat holding at least 64 bytes
(<req-top-010>). rx_unpack's segment handout rule (<segment-handout-rx-unpack>,
REQ-UPK-009) is one such choice, judged in Step 1; no part of it is here.
-/

namespace mac_top_pack_unpack_pilot.spec.formal

open eth_mac_crc_pilot.spec.formal (crc32)

def RxState.init (p : Params) : RxState := { ports := Array.replicate p.MAX_PORTS {} }

/-! ## D13, D14: delineation and causes -/

/-- 802.3 lengthError (D14 LEN, spec <cause-len>), for the length/type field LT
and N = L - 18. -/
def lenError (lt n : Nat) : Bool :=
  (46 ≤ lt && lt ≤ 1500 && lt != n) || (lt < 46 && n > 46) || (1501 ≤ lt && lt ≤ 1535)

/-- D14 DA_MISMATCH: the address check (802.3 4.2.4.1.1, spec <cause-da-mismatch>). -/
def addrPasses (c : PortCfg) (da : BitVec 48) : Bool :=
  c.promisc || da == c.macSa || da == BitVec.allOnes 48 ||
    (isGroupMac da && c.mcRxEn && c.mcList.contains da)

/-- What a frame that ended gives: its packet if delivered, its STAT-RX event,
and the ERR-RX event it raises, on rx_unpack's lanes or mac_core's. -/
structure RxOutcome where
  pkt : Option RxPkt := none
  /-- The IF-PRX cycle of its /S/ column. -/
  sCycle : Nat := 0
  /-- Its bytes' slots (`RxDec.marks`). -/
  marks : List (Nat × Nat) := []
  /-- The port's slot index of its /S/ cycle (A5). -/
  sSlot : Nat := 0
  /-- Its STAT-RX event, if it has RXDESC entries. -/
  stat : Option RxStatExp := none
  err : Option (List ErrRxCode) := none
  core : Option (List ErrRxCode) := none
  /-- Coverage: the frame (port and speed filled in by `prxPhase`). -/
  cov : RxEndCov := {}
  deriving Inhabited

/-- D13 and D14 for a frame, as `rxOutcome` gives it, before its /S/ cycle is
added. -/
def rxOutcomeOf (p : Params) (c : PortCfg) (cycle : Nat) (d : RxDec) : RxOutcome :=
  let bs := d.bytesRev.reverse
  let l := bs.length
  let cov : RxEndCov := { len := l, lenMod8 := l % 8, segSize := segSizeCode p l, da := daClass bs }
  if !d.enAtS then { cov := { cov with disabled := true } }
  else if l < 64 then
    let cov := { cov with runt := true, runtInCycle := d.sCycle == cycle }
    if d.sCycle == cycle then { core := some [.RX_RUNT], cov }
    else
      let (mc, bc) := daBits bs
      { stat := some { drop := true, len := l, mc, bc }, err := some [.RX_RUNT], cov }
  else
    let tooLong := l > c.maxLen
    let v := bs.take c.maxLen
    let fcs := d.errChar || d.seqErr || (!tooLong && crc32 v != crcResidue)
    let frameErr := tooLong || d.errChar || d.seqErr || fcs || d.sfdBad
    let lt := (v.getD 12 0).toNat * 256 + (v.getD 13 0).toNat
    let ctl := lt == 0x8808
    let lenErr := !frameErr && !ctl && lenError lt (l - 18)
    let da := c.addrCheckEn && !frameErr && !ctl && !addrPasses c (macOfBytes v)
    let cause := Cause.all.filter fun
      | .TOO_LONG => tooLong | .ERR_CHAR => d.errChar | .SEQ_ERR => d.seqErr | .FCS => fcs
      | .LEN => lenErr | .INT_DROP => false | .DA_MISMATCH => da | .BAD_SFD => d.sfdBad
    let drop := (d.sfdBad && c.dropBadSfd) || (ctl && c.dropCtl)
    let oor := 1501 ≤ lt && lt ≤ 1535
    let (mc, bc) := daBits v
    { pkt := if drop then none else some { bytes := v, cause }, sCycle := d.sCycle, marks := d.marks
      stat := some { drop, len := v.length, mc, bc, ctl, cause
                     oor := if lenErr then some oor else none }
      err := if cause.isEmpty then none else some (cause.map ErrRxCode.ofCause)
      cov := { cov with cause := causeBits cause, delivered := !drop, ctl, oor, da := daClass v } }

/-- D13 and D14 for a decoded frame ending in IF-PRX cycle `cycle`
(spec <d13>, <d14>, <check-order>), with the port's configuration at its end
and cfg_port_en_rx at its /S/.

A frame on a port disabled at /S/ has no RXDESC entry: it raises no STAT-RX or
ERR-RX event and counts in the cycle's STAT-RXD n_dis (<check-order-1>,
<statrxd-n-dis>). A runt raises RX_RUNT only, whatever else the frame held
(<errrx-rx-runt>): from mac_core if it starts and ends in one IF-PRX cycle (no
RXDESC entry; counted in STAT-RXD n_runt, <statrxd-n-runt>), otherwise from
rx_unpack with its EOP entry, with a STAT-RX event of drop = 1, len L, no cause
and ctl = 0 (a control frame is at least 64 B, <rxdesc-ctl>). Every other frame
reaches rx_unpack, delivered or dropped (cfg_drop_bad_sfd, cfg_drop_ctl of the
port, <cfg-drop-bad-sfd>, <cfg-drop-ctl>): one STAT-RX event with its fields,
len being the bytes delivered (cut to cfg_max_pkt_bytes, <d13>), and one ERR-RX
event with its cause bits if it has any (<errrx-too-long-err-char-seq-err-fcs-len>);
DA_MISMATCH only with the port's cfg_addr_check_en = 1 (<cfg-addr-check-en>,
<cause-da-mismatch>). Every outcome carries its /S/ cycle (A5, REQ-TOP-014). -/
def rxOutcome (p : Params) (c : PortCfg) (cycle : Nat) (d : RxDec) : RxOutcome :=
  { rxOutcomeOf p c cycle d with sCycle := d.sCycle, sSlot := d.sSlot }

/-! ## D11, D12: decoding -/

/-- D12 rule 2 (spec <d12-r2>): the lanes of a column inside a frame. Gives the
decoder and whether the frame ended. A control code D12 does not name (a
reserved code, or /S/, /I/ or 0x9C outside lane 0) is taken as reserved. -/
def rxLanes : RxDec → List Lane → Nat → RxDec × Bool
  | d, [], _ => (d, false)
  | d, l :: rest, k =>
    if !l.ctrl then rxLanes { d with bytesRev := l.byte :: d.bytesRev } rest (k + 1)
    else if l.byte == Code.error then
      rxLanes { d with bytesRev := l.byte :: d.bytesRev, errChar := true } rest (k + 1)
    else if l.byte == Code.term then (d, true)
    else if k == 0 && (l.byte == Code.start || l.byte == Code.idle || l.byte == Code.seq) then
      ({ d with seqErr := true }, true)
    else ({ d with errChar := true }, true)

/-- REQ-TOP-018 (RX delivery, spec <req-top-018>): record that the frame's
bytes so far came by the port's slot `idx`. -/
def RxDec.mark (idx : Nat) (d : RxDec) : RxDec :=
  let n := d.bytesRev.length
  match d.marks.getLast? with
  | some (i, _) =>
    if i == idx then { d with marks := d.marks.dropLast ++ [(idx, n)] }
    else { d with marks := d.marks ++ [(idx, n)] }
  | none => { d with marks := [(idx, n)] }

/-- Coverage: an ended frame's position fields, from its decoder `d`, the
column `j` and lane `k` of the code that ends it. -/
def RxEndCov.withPos (p : Params) (v : RxEndCov) (d : RxDec) (j k : Nat) : RxEndCov :=
  let sCol := d.sAt.getD p.OUT_N
  let (prevS, prevTCol, prevTLane, idle) := d.gapPrev.getD (0, 0, 0, 0)
  let big := 64 ≤ v.len
  { v with sCol, tCol := j, tLane := k, prevS, prevTCol, prevTLane, idleCols := idle
           stCol := if big then 1 + 32 * sCol + j else 0
           tPos := if big then 1 + 8 * j + k else 0
           gapST := if big && d.gapPrev.isSome then 1 + 128 * prevS + 4 * prevTCol + min idle 3 else 0
           gapLane := if big && d.gapPrev.isSome then 1 + 4 * prevTLane + min idle 3 else 0 }

/-- D12 for one column, column `j` of its cycle, the port's slot `idx`
(spec <d12-r1>, <d12-r2>). Outside a frame only /S/ in lane 0 after a column of
only /I/, a column with /T/, or a sequence ordered set starts one; its lane 7
is the SFD (<d13>). Gaps between frames are free (A5 bounds only the rate,
`a5Phase`). -/
def rxColumn (p : Params) (c : PortCfg) (cycle idx : Nat) (acc : RxDec × List RxOutcome)
    (jc : Nat × Column) : RxDec × List RxOutcome :=
  let (j, col) := jc
  let (d, outs) := acc
  let prevOk := isIdleColumn col || col.any (·.isCtl Code.term) ||
    col.head?.any (·.isCtl Code.seq)
  let prevT := col.any (·.isCtl Code.term)
  if d.inFrame then
    match rxLanes d col 0 with
    | (d', true) =>
      let k := (col.findIdx? fun l => l.ctrl && l.byte != Code.error).getD 0
      let d' := d'.mark idx
      let o := rxOutcome p c cycle d'
      let sCol := d.sAt.getD p.OUT_N
      ({ prevOk, prevT, last := some (sCol, j, k) },
       outs ++ [{ o with cov := o.cov.withPos p d j k }])
    | (d', false) => ({ d'.mark idx with prevOk, prevT }, outs)
  else if d.prevOk && col.head?.any (·.isCtl Code.start) then
    ({ inFrame := true, sfdBad := !(col.getD 7 default).isData Code.sfd, enAtS := c.enRx, sCycle := cycle
       sSlot := idx, prevOk, prevT, sAt := some j, gapPrev := d.last.map (fun (s, t, l) => (s, t, l, d.idle)) },
     outs)
  else ({ d with prevOk, prevT, idle := d.idle + 1 }, outs)

/-- What one IF-PRX cycle gives besides the port's new state: coverage (the
frames that ended, the column of the first /S/ that starts a frame with whether
the column before held /T/, the frames started) and, for A5, each ended
frame's /S/ cycle and L. -/
structure PrxFrames where
  ends : List RxEndCov := []
  firstS : Option (Nat × Bool) := none
  starts : Nat := 0
  /-- 1 + the /S/ column of a frame left open at the cycle's end, if it
  started in the cycle; 0 otherwise. -/
  openCol : Nat := 0
  /-- A5: each frame that ended, as the port's slot index of its /S/ cycle and
  L (spec <a5>). -/
  lens : List (Nat × Nat) := []
  deriving Inhabited

/-- Phase 2: an IF-PRX cycle of a port not in reset (spec <d11> to <d15>).
Delivered packets join D_p with their /S/ cycle and their bytes' slots; each
frame with RXDESC entries owes its STAT-RX event and ERR-RX event; the cycle
owes one STAT-RXD record if it ends frames with no RXDESC entry: runts in one
cycle (n_runt) and frames of a port disabled at /S/ (n_dis); n_lost is 0, as
no packet is lost under A1 to A8 (<req-top-009>,
<stat-rxd-counts-of-frames-with-no-rxdesc>). STAT-RXD records queue in IF-PRX
cycle order over all ports (<statistics>, impact_rev615.md Q14). -/
def prxPhase (p : Params) (cfg : List PortCfg) (cycle : Nat) (st : RxState)
    (prx : Option (Nat × List Column)) :
    RxState × PrxFrames :=
  match prx with
  | none => (st, {})
  | some (q, cols) =>
    let c := cfgAt cfg q
    if p.MAX_PORTS ≤ q || c.rst then (st, {}) else
    st.ports.getD q {} |> fun pt =>
      let (dec, outs, firstS, starts) := ((List.range cols.length).zip cols).foldl
        (fun (acc : RxDec × List RxOutcome × Option (Nat × Bool) × Nat) jc =>
          let (d, outs, firstS, starts) := acc
          let isS := !d.inFrame && d.prevOk && jc.2.head?.any (·.isCtl Code.start)
          let (d', outs') := rxColumn p c cycle pt.nslots (d, outs) jc
          (d', outs', if isS && firstS.isNone then some (jc.1, d.prevT) else firstS,
           starts + isS.toNat))
        ({ pt.dec with sAt := none }, [], none, 0)
      let openCol := match dec.inFrame, dec.sAt with
        | true, some j => 1 + j
        | _, _ => 0
      let ends := outs.map fun o =>
        let v := o.cov
        let s := c.speed
        { v with port := BitVec.ofNat portW q, speed := BitVec.ofNat speedW s
                 lenRange := if v.cause.getLsbD Cause.LEN.bit then 1 + v.oor.toNat else 0
                 runtKind := if v.runt then 1 + v.runtInCycle.toNat else 0
                 daSpeed := 4 * v.da + s
                 fcsSpeed := if v.cause.getLsbD Cause.FCS.bit then 1 + s else 0 }
      let delivered := outs.filter (·.pkt.isSome)
      let pkts := outs.filterMap (·.pkt)
      let nRunt := outs.countP (·.cov.runtInCycle)
      let nDis := outs.countP (·.cov.disabled)
      let rxd : List (Nat × RxdRec) := if nRunt + nDis > 0 then [(q, { nRunt, nDis })] else []
      let pt := { pt with dec, expect := pt.expect ++ pkts
                          expectAt := pt.expectAt ++ delivered.map (·.sCycle)
                          expectMarks := pt.expectMarks ++ delivered.map (·.marks)
                          rcvd := pt.rcvd + (pkts.map (·.bytes.length)).sum
                          stat := { pt.stat with exp := pt.stat.exp ++ outs.filterMap (·.stat) }
                          err := { pt.err with exp := pt.err.exp ++ outs.filterMap (·.err)
                                               coreExp := pt.err.coreExp ++ outs.filterMap (·.core) } }
      ({ st with ports := st.ports.setIfInBounds q pt, rxdExp := st.rxdExp ++ rxd },
       { ends, firstS, starts, openCol, lens := outs.map fun o => (o.sSlot, o.cov.len) })

/-- A5 (spec <a5>, <d11>): an invalid IF-PRX cycle of a port in range and not in
reset finds it between frames. -/
def prxGapOk (p : Params) (cfg : List PortCfg) (st : RxState) (i : RxIn) : Bool :=
  i.prx.isSome || p.MAX_PORTS ≤ i.slot || (cfgAt cfg i.slot).rst ||
    !(st.ports.getD i.slot {}).dec.inFrame

/-! ## A5 rate (spec <a5>, <req-top-017>) -/

/-- G, the owned slots an alignment-marker gap may take, for speed code s:
1, 2, 4 and 2 at 200G, 400G, 800G and 1.6T (spec <req-top-017>; A5 uses it,
impact_rev615.md Q5). -/
def amGap (s : Nat) : Nat :=
  match s with
  | 0 => 1
  | 1 => 2
  | 2 => 4
  | _ => 2

/-- A5 (spec <a5>): the bytes a frame counts for, 8 + L + 12 (preamble and SFD,
the frame, a 12-byte average gap). -/
def a5Bytes (len : Nat) : Nat := 8 + len + 12

/-- A5 (spec <a5>, <req-top-017>): the bucket depth of a port of configuration
c, G × 8 × OUT_N bytes. -/
def a5Depth (p : Params) (c : PortCfg) : Nat := amGap c.speed * (wordBytes * p.OUT_N)

/-- A5 (spec <a5>): X of a frame of L bytes
whose /S/ is in the port's slot s and whose end is in slot e, given the X and
end slot of the port's frame before it, if any. X is the largest excess
(sum of 8 + L + 12) - n × 8 × OUT_N over the windows of n consecutive slots of
the port that end with slot e and hold each of their frames whole, this one
last: X = W + max(-(e - s + 1) × 8 × OUT_N, X_before - (e - e_before) × 8 × OUT_N).
A5 bounds the frames that start and end within a window by (n + G) × 8 × OUT_N,
so it holds exactly when every frame's X is at most G × 8 × OUT_N. Windows
hold their frames whole, from a frame's /S/ slot to the end slot of the last
frame (spec <a5>, "the frames that start and end within them"). -/
def a5Next (p : Params) (before : Option (Int × Nat)) (s e len : Nat) : Int :=
  let slot : Int := wordBytes * p.OUT_N
  let own : Int := -((e - s + 1 : Nat) : Int) * slot
  (a5Bytes len : Int) + match before with
    | none => own
    | some (x, e0) => max own (x - ((e - e0 : Nat) : Int) * slot)

/-- A5 (spec <a5>): the port's excess now, drained by the slots since its last
frame ended, 0 at most (debug row `prxBucket`); `nslots` counts this cycle's
slot. -/
def RxPort.bktLevel (p : Params) (pt : RxPort) : Nat :=
  match pt.a5X with
  | none => 0
  | some x => (x - ((pt.nslots - 1 - pt.a5End : Nat) : Int) * (wordBytes * p.OUT_N : Nat)).toNat

/-- A5 (spec <a5>): the frames that ended in the port's slot `e` (`PrxFrames.lens`,
in stream order), each judged by `a5Next`. Gives the port with its last X and
end slot, and the largest X of these frames (`none` with none). -/
def a5Slot (p : Params) (e : Nat) (pt : RxPort) (fr : PrxFrames) : RxPort × Option Int :=
  fr.lens.foldl
    (fun (acc : RxPort × Option Int) (sl : Nat × Nat) =>
      let (pt, peak) := acc
      let x := a5Next p (pt.a5X.map (·, pt.a5End)) sl.1 e sl.2
      ({ pt with a5X := some x, a5End := e }, some (match peak with | some m => max m x | none => x)))
    (pt, none)

/-- Phase 3, A5 rate (spec <a5>, <req-top-017>): the
frames that ended in this IF-PRX cycle of port q = prx_port (q in range and not
in reset), whose slot index is the port's `nslots` (the slot phase comes
after), are judged by `a5Next`: each keeps X <= G × 8 × OUT_N, G per speed as
REQ-TOP-017. Runts and frames of a port disabled at /S/ count; a frame still in
progress is judged when it ends, so the verdict comes at its /T/ cycle. -/
def a5Phase (p : Params) (cfg : List PortCfg) (_cycle q : Nat) (st : RxState) (fr : PrxFrames) :
    RxState × Bool :=
  let c := cfgAt cfg q
  if p.MAX_PORTS ≤ q || c.rst then (st, true) else
  let pt := st.ports.getD q {}
  let (pt, peak) := a5Slot p pt.nslots pt fr
  ({ st with ports := st.ports.setIfInBounds q pt }, peak.all (· ≤ (a5Depth p c : Int)))

/-! ## D16: client RX beats -/

/-- Phase 4: the cycle is a slot of its port (spec <d16>, <sig-prx-port>),
the port's next in its slot numbering, and joins the history of IF-PRX cycles
(`RxState.hist`, the last 16). The beat paired with it may carry the bytes of
the port's delivered packets and, of the frame it is receiving, those it may
deliver. The slot is recorded whoever owns it: the port map (pcs_map_member,
testbench-side) is not read, so no MAC output the model expects depends on it
(spec <conv-port-map>: the MAC has no port-map input; <a4>, <a5>). -/
def slotPhase (p : Params) (cfg : List PortCfg) (st : RxState) (cycle slot : Nat) : RxState :=
  let c := cfgAt cfg slot
  let pt := st.ports.getD slot {}
  let d := pt.dec
  let open_ := if d.inFrame && d.enAtS then min d.bytesRev.length c.maxLen else 0
  { st with
    ports := st.ports.modify slot fun pt => { pt with nslots := pt.nslots + 1 }
    hist := ({ port := slot, cycle, idx := pt.nslots, avail := pt.rcvd + open_
               lenient := p.MAX_PORTS ≤ slot || c.rst } :: st.hist).take
      rxDelays.length }

/-- The slot index by which byte b of a frame is due on IF-RXC: the port's
second slot after the IF-PRX cycle holding it (REQ-TOP-018, RX delivery,
spec <req-top-018>). -/
def dueOf (marks : List (Nat × Nat)) (b : Nat) : Option Nat :=
  (marks.find? fun (_, n) => b < n).map (·.1 + 2)

/-- The frame in progress is one the MAC will deliver, as far as is known:
enabled at its /S/, 64 bytes or more, and not dropped for its SFD or, once
bytes 12 and 13 are in, its type by the port's cfg_drop_bad_sfd and
cfg_drop_ctl (spec <d13>, <cfg-drop-bad-sfd>, <cfg-drop-ctl>). Under 64 bytes it
may still be a runt, never delivered (D13), and a packet open at a beat's end
must have 64 bytes delivered (spec <req-top-010>), so none of its segments is
owed before then: a top-level bound, not rx_unpack's handout rule. -/
def frameOwed (c : PortCfg) (d : RxDec) : Bool :=
  let n := d.bytesRev.length
  let ctl := 14 ≤ n && d.bytesRev.getD (n - 13) 0 == 0x88 && d.bytesRev.getD (n - 14) 0 == 0x08
  d.enAtS && 64 ≤ n && !(d.sfdBad && c.dropBadSfd) && !(ctl && c.dropCtl)

/-- REQ-TOP-018 (RX delivery, spec <req-top-018>): the slot index by which the
port's first segment not yet on IF-RXC is due, if one is known: the next
segment of the head of D_p, or, with D_p empty, of the frame in progress
once its bytes fill that segment. Segments of a port come out in order, and a
later segment's last byte comes no earlier, so this is the earliest due of all
its segments not yet out. -/
def firstDue (p : Params) (c : PortCfg) (pt : RxPort) : Option Nat :=
  let sb := p.segBytes
  let done := (pt.rxc.map (·.length)).getD 0 / sb
  match pt.expect.head?, pt.expectMarks.head? with
  | some k, some m =>
    if done * sb < k.bytes.length then dueOf m (min ((done + 1) * sb) k.bytes.length - 1) else none
  | _, _ =>
    let d := pt.dec
    if d.inFrame && frameOwed c d && (done + 1) * sb ≤ min d.bytesRev.length c.maxLen then
      dueOf d.marks ((done + 1) * sb - 1)
    else none

/-- The /S/ cycle of the packet whose SOP segment comes next on IF-RXC: the
head of D_p, or the frame in progress (REQ-TOP-014 tracker, <req-top-014>). -/
def RxPort.nextSAt (pt : RxPort) : Option Nat :=
  match pt.expectAt.head? with
  | some t => some t
  | none => if pt.dec.inFrame then some pt.dec.sCycle else none

/-- The cycle's IF-RXC beat against D_p, whatever the RX pipeline delay
(spec <d16>, <req-top-008>, <req-top-010>). With rxc_vld = 1 for a port in range
and not in reset, its segments continue or open the port's packet; an EOP
segment closes it, and the packet is judged against the head of D_p.
REQ-TOP-010: valid segments contiguous, at most 2 SOP and 2 EOP, no SOP inside
a packet and no segment outside one, rxc_eop_err the OR of the causes, and a
packet still open at the end of the beat has at least 64 bytes. Gives the
state after the beat and the verdicts. -/
def beatPhase (p : Params) (cfg : List PortCfg) (cycle : Nat) (st : RxState)
    (rxc : Option (Nat × List RxSeg)) (contig : Bool) : RxState × RxChecks :=
  match rxc with
  | none => (st, {})
  | some (q, segs) =>
    if p.MAX_PORTS ≤ q then (st, { beatsOk := false }) else
    if (cfgAt cfg q).rst then (st, {}) else
    let shape := contig && segs.countP (·.sop) ≤ 2 && segs.countP (·.eop) ≤ 2
    let (pt, ok, pkts, lat) := segs.foldl
      (fun (acc : RxPort × Bool × List RxcPkt × List (Nat × Nat)) s =>
        let (pt, ok, pkts, lat) := acc
        let lat := match pt.rxc, s.sop, pt.nextSAt with
          | none, true, some t => lat ++ [(q, cycle - t)]
          | _, _, _ => lat
        let (cur, ok) : Option Bytes × Bool :=
          match pt.rxc with
          | none => if s.sop then (some s.bytes, ok) else (none, false)
          | some bs => if s.sop then (some s.bytes, false) else (some (bs ++ s.bytes), ok)
        match cur with
        | some bs =>
          if s.eop then
            let observed : RxPkt := { bytes := bs, cause := s.cause }
            ({ pt with rxc := none, expect := pt.expect.drop 1, expectAt := pt.expectAt.drop 1
                       expectMarks := pt.expectMarks.drop 1 },
             ok && s.err == !s.cause.isEmpty,
             pkts ++ [{ port := q, observed, expected := pt.expect.head? }], lat)
          else ({ pt with rxc := some bs }, ok, pkts, lat)
        | none => (pt, ok, pkts, lat))
      (st.ports.getD q {}, shape, [], [])
    let ok := ok && pt.rxc.all (64 ≤ ·.length)
    let pt := { pt with sent := pt.sent + (segs.map (·.bytes.length)).sum }
    ({ st with ports := st.ports.setIfInBounds q pt }, { beatsOk := ok, pkts, sopLatency := lat })

/-- D16, REQ-TOP-015 (spec <sig-rxc-port>, <req-top-015>) for one RX pipeline
delay, `slot` being the IF-PRX cycle that delay pairs the cycle with: rxc_port
is that cycle's prx_port; with no such cycle in the stretch (the first D
cycles after the global reset, REQ-TOP-015) it is don't-care. The IF-PRX
history restarts only with the stretch, never at cfg_port_rst. -/
def delayPortOk (slot : Option RxSlot) (rxcPort : Nat) : Bool :=
  slot.all (·.port == rxcPort)

/-- D16 (spec <d16>) for one delay, the beat paired with IF-PRX cycle `slot`
(none: before the stretch): a beat with a valid segment of a port in range and
not in reset is of a slot of its port (`delayPortOk`), and its port has sent no
byte it had not received by that cycle (`sent` after the beat): D16's "a beat
carries no byte that arrived in a later IF-PRX cycle of the port than its
own". The port map
is not read (spec <conv-port-map>, <a4>, <a5>, <sig-prx-port>): a slot naming
an id outside the map is invalid (A5, prxSlotPortLegal) and that id's port is
disabled (A8, portMapLegal) and drained (rxEnableChangesWhenDrained), so it has
received no byte it has not sent, and any valid segment on its beat already
fails this bound. -/
def delayBeatOk (p : Params) (cfg : List PortCfg) (st : RxState) (slot : Option RxSlot)
    (rxc : Option (Nat × List RxSeg)) : Bool :=
  match rxc with
  | none => true
  | some (q, segs) =>
    segs.isEmpty || p.MAX_PORTS ≤ q || (cfgAt cfg q).rst ||
      slot.any fun s => s.lenient || (st.ports.getD q {}).sent ≤ s.avail

/-- REQ-TOP-018 (spec <req-top-018>) for one delay: after the beat paired with
IF-PRX cycle `slot`, every segment of the slot's port due by that slot is on
IF-RXC. Nothing is owed for a slot in reset or out of range. The port map is
not read (spec <conv-port-map>): a port outside the map is disabled and drained (A8), so
it owes no segment. -/
def delayDeliveryOk (p : Params) (cfg : List PortCfg) (st : RxState) (slot : Option RxSlot) : Bool :=
  slot.all fun s =>
    s.lenient || (cfgAt cfg s.port).rst ||
      (firstDue p (cfgAt cfg s.port) (st.ports.getD s.port {})).all (s.idx < ·)

/-- Phase 5: the cycle's IF-RXC beat (spec <d16>, <sig-rxc-port>). `beatPhase`
judges it against D_p. Then each RX pipeline delay D still alive
(`RxState.cands`) pairs the cycle with the IF-PRX cycle D cycles back
(`RxState.hist`, which holds this cycle first), so port p's k-th IF-RXC beat
pairs with p's k-th IF-PRX cycle, and is judged in three stages, each on the
delays the stage before kept: rxc_port (`delayPortOk`), the beat's bytes
(`delayBeatOk`), REQ-TOP-018 (`delayDeliveryOk`). A delay that fails a stage
dies; a stage's verdict is false on the cycle it leaves no delay alive, so a
failure is reported once, by the stage that kills the last delays. With no
delay left the beats are judged no further (impact_rev615.md Q3). Coverage: a
cycle with rxc_vld = 0 whose rxc_port names a port of the port map is an empty
beat of that port (rxc_port is valid every cycle, spec <req-top-015>). -/
def rxcPhase (p : Params) (cfg : List PortCfg) (cycle : Nat) (st : RxState)
    (rxc : Option (Nat × List RxSeg)) (rxcPort : Nat) (contig : Bool) : RxState × RxChecks :=
  let (st, ck) := beatPhase p cfg cycle st rxc contig
  let slot := fun (d : Nat) => st.hist[d]?
  let p1 := st.cands.filter fun d => delayPortOk (slot d) rxcPort
  let p2 := p1.filter fun d => delayBeatOk p cfg st (slot d) rxc
  let p3 := p2.filter fun d => delayDeliveryOk p cfg st (slot d)
  let c := cfgAt cfg rxcPort
  let emptySlot :=
    if rxc.isNone && rxcPort < p.MAX_PORTS && c.inMap && !c.rst then some rxcPort else none
  ({ st with cands := p3 },
   { ck with portOk := st.cands.isEmpty || !p1.isEmpty, calendarOk := p1.isEmpty || !p2.isEmpty
             deliveryOk := p2.isEmpty || !p3.isEmpty, cands := p3
             pairCycle := p3.head?.bind fun d => if d ≤ cycle then some (cycle - d) else none
             slotDelay := match rxc, p3.head? with
               | some (q, _), some d => some (q, d)
               | _, _ => none
             emptySlot })

/-! ## Step -/

/-- Phase 1: a rising cfg_port_en_rx sets in_frame = 0 (spec <d12>) and
restarts the port's A5 bucket; so does a change of cfg_port_speed
(spec <a5>, impact_rev615.md Q4). -/
def rxEnablePhase (p : Params) (cfg : List PortCfg) (st : RxState) : RxState :=
  let ports := (List.range p.MAX_PORTS).foldl
    (fun ports q =>
      let c := cfgAt cfg q
      ports.modify q fun pt =>
        let pt := if c.enRx && !pt.enPrev then { pt with dec := {}, a5X := none } else pt
        let pt := if c.speed != pt.speedPrev then { pt with a5X := none } else pt
        { pt with enPrev := c.enRx, speedPrev := c.speed })
    st.ports
  { st with ports }

/-- Phase 6, STAT-RX and STAT-RXD (spec <statistics>,
<stat-rx-statistics-events-from-rx-unpack>, <stat-rxd-counts-of-frames-with-no-rxdesc>).
Per port, each STAT-RX event must be the next one the model expects, in packet
order, field by field (`RxStatExp.agrees`). STAT-RXD records are compared in
IF-PRX cycle order over all ports, port and counts, with no order relative to
STAT-RX (impact_rev615.md Q14). They are paired as both arrive, since the spec
fixes no delay. Ports reset in the stretch are not compared. -/
def rxStatPhase (p : Params) (st : RxState) (events : List RxStatEvent) : RxState × Bool :=
  let st := events.foldl
    (fun st e => { st with ports := st.ports.modify e.port fun pt =>
      { pt with stat := { pt.stat with obs := pt.stat.obs ++ e.rx.toList } } })
    st
  let (ports, ok) := (List.range p.MAX_PORTS).foldl
    (fun (acc : Array RxPort × Bool) q =>
      let (ports, ok) := acc
      let pt := ports.getD q {}
      let s := pt.stat
      let (exp, obs, ok1) := pairEvents RxStatExp.agrees s.exp s.obs
      (ports.setIfInBounds q { pt with stat := { exp, obs } }, ok && (pt.hadReset || ok1)))
    (st.ports, true)
  let reset := fun (q : Nat) => (ports.getD q {}).hadReset
  let obs := events.filterMap fun e => e.rxd.map (e.port, ·)
  let (rxdExp, rxdObs, ok2) := pairEvents (· == ·) (st.rxdExp.filter (!reset ·.1))
    ((st.rxdObs ++ obs).filter (!reset ·.1))
  ({ st with ports, rxdExp, rxdObs }, ok && ok2)

/-- At the end, no STAT-RX event of a port missing or extra
(spec <statistics>). -/
def RxPort.statsDone (pt : RxPort) : Bool :=
  pt.hadReset || (pt.stat.exp.isEmpty && pt.stat.obs.isEmpty)

/-- At the end, no STAT-RX event or STAT-RXD record missing or extra
(spec <statistics>); the STAT-RXD records of ports reset in the stretch are
not compared. -/
def RxState.statsDone (st : RxState) : Bool :=
  let reset := fun (q : Nat) => (st.ports.getD q {}).hadReset
  st.ports.all (·.statsDone) && (st.rxdExp.filter (!reset ·.1)).isEmpty &&
    (st.rxdObs.filter (!reset ·.1)).isEmpty

/-- Phase 6, ERR-RX (spec <check-error-events>,
<err-tx-and-err-rx-error-events-to-csr-mo>). Per port and per lane
(rx_unpack's, mac_core's), each event must be the next one the model expects,
in packet order, with the same codes; they are paired as both arrive, since
the spec fixes no delay. Ports reset in the stretch are not compared. -/
def rxErrPhase (p : Params) (st : RxState) (ev core : List (Nat × List ErrRxCode)) :
    RxState × Bool :=
  let st := ev.foldl
    (fun st (q, cs) => { st with ports := st.ports.modify q fun pt =>
      { pt with err := { pt.err with obs := pt.err.obs ++ [cs] } } })
    st
  let st := core.foldl
    (fun st (q, cs) => { st with ports := st.ports.modify q fun pt =>
      { pt with err := { pt.err with coreObs := pt.err.coreObs ++ [cs] } } })
    st
  let (ports, ok) := (List.range p.MAX_PORTS).foldl
    (fun (acc : Array RxPort × Bool) q =>
      let (ports, ok) := acc
      let pt := ports.getD q {}
      let e := pt.err
      let (exp, obs, ok1) := pairEvents (· == ·) e.exp e.obs
      let (coreExp, coreObs, ok2) := pairEvents (· == ·) e.coreExp e.coreObs
      (ports.setIfInBounds q { pt with err := { exp, obs, coreExp, coreObs } },
       ok && (pt.hadReset || (ok1 && ok2))))
    (st.ports, true)
  ({ st with ports }, ok)

/-- At the end, no ERR-RX event missing or extra on either lane. -/
def RxPort.errsDone (pt : RxPort) : Bool :=
  pt.hadReset ||
    (pt.err.exp.isEmpty && pt.err.obs.isEmpty && pt.err.coreExp.isEmpty && pt.err.coreObs.isEmpty)

/-- Phase 7: cfg_port_rst empties the port and sets in_frame = 0
(spec <cfg-port-rst>, <req-top-016>), keeping its slot numbering; its A5
bucket restarts. Nothing is owed for the port's pending slots. -/
def rxResetPhase (p : Params) (cfg : List PortCfg) (st : RxState) : RxState :=
  let ports := (List.range p.MAX_PORTS).foldl
    (fun ports q =>
      if (cfgAt cfg q).rst then
        ports.modify q fun pt =>
          { hadReset := true, enPrev := pt.enPrev, nslots := pt.nslots, speedPrev := pt.speedPrev }
      else ports)
    st.ports
  { st with ports
            hist := st.hist.map fun s =>
              if (cfgAt cfg s.port).rst then { s with lenient := true } else s }

/-- A8 at each cfg_port_en_rx change (spec <a8>): "Software clears a port's
enable only after its traffic in that direction has stopped and drained ...
cfg_port_en_rx once no frame of the port is in progress on IF-PRX and its last
packet has left IF-RXC. So a port is never disabled, or re-enabled, while a
frame of its own is in flight. Abrupt stops use cfg_port_rst." Per port not in
reset:

- cfg_port_en_rx falling: after the cycle's IF-PRX and IF-RXC beat, no frame
  of the port in progress on IF-PRX, no delivered packet of it still owed to
  IF-RXC and none open there;
- cfg_port_en_rx rising: no frame of the port in progress on IF-PRX before the
  cycle (`pre`, the state D12's rising-enable rule would reset).

A change that breaks this is an environment failure; the model does not
define what follows it. -/
def rxEnableOk (p : Params) (cfg : List PortCfg) (pre post : RxState) : Bool :=
  (List.range p.MAX_PORTS).all fun q =>
    let c := cfgAt cfg q
    let a := pre.ports.getD q {}
    let b := post.ports.getD q {}
    c.rst || a.enPrev == c.enRx ||
      (if c.enRx then !a.dec.inFrame
       else !b.dec.inFrame && b.expect.isEmpty && b.rxc.isNone)

/-- Coverage: an invalid IF-PRX cycle counts toward its port's run of
invalid cycles; a valid one ends it. -/
def invalidPhase (p : Params) (st : RxState) (i : RxIn) : RxState :=
  match i.prx with
  | some (q, _) => { st with ports := st.ports.modify q ({ · with invalid := 0 }) }
  | none =>
    if i.slot < p.MAX_PORTS then
      { st with ports := st.ports.modify i.slot fun pt => { pt with invalid := pt.invalid + 1 } }
    else st

/-- Coverage of the cycle's IF-PRX slot, for a prx_port in 0..MAX_PORTS-1:
`invalid` is the port's run of invalid cycles before it; frame starts x frame
ends on a valid cycle (spec <scenario-cards-and-stimulus-p19>). -/
def prxCycleCov (p : Params) (cfg : List PortCfg) (i : RxIn) (invalid : Nat) (fr : PrxFrames) :
    Option PrxCycleCov :=
  if p.MAX_PORTS ≤ i.slot then none else
  let ends := fr.ends.length
  some { port := BitVec.ofNat portW i.slot, speed := BitVec.ofNat speedW (cfgAt cfg i.slot).speed
         owned := idUsed p cfg i.slot, valid := i.prx.isSome, after := invalid
         sCol := (fr.firstS.map (·.1)).getD p.OUT_N, minIpg := fr.firstS.any (·.2)
         starts := fr.starts, ends, openCol := fr.openCol
         startsEnds := if i.prx.isSome then 1 + 4 * min fr.starts 3 + min ends 3 else 0 }

/-- The `rxcBeat` event: the cycle's IF-RXC beat, or the empty beat
(rxc_vld = 0) of a port of the port map (spec <d16>, <req-top-015>, <conv-port-map>). -/
def rxcBeatCov (p : Params) (cfg : List PortCfg) (i : RxIn) (r : RxStep) : Option BeatCov :=
  match i.rxc with
  | some (q, segs) =>
    some { port := BitVec.ofNat portW q, speed := BitVec.ofNat speedW (cfgAt cfg q).speed
           segs := segs.length, sops := segs.countP (·.sop), eops := segs.countP (·.eop)
           sopSeg := (segs.findIdx? (·.sop)).getD p.NUM_SEG }
  | none =>
    r.checks.emptySlot.map fun q =>
      { port := BitVec.ofNat portW q, speed := BitVec.ofNat speedW (cfgAt cfg q).speed
        sopSeg := p.NUM_SEG }

/-- The `rxcEop` events: the IF-RXC beat's EOP segments in wire order. -/
def rxcEopCovs (p : Params) (i : RxIn) : List EopCov :=
  match i.rxc with
  | none => []
  | some (q, segs) =>
    let eops := ((List.range segs.length).zip segs).filter (·.2.eop)
    let sops := segs.map (·.sop)
    let ends := segs.map (·.eop)
    eops.map fun (ws, s) =>
      { eopCov p.segBytes ws s.bytes.length eops.length (sopOfEop sops ends ws) with
        port := BitVec.ofNat portW q, cause := causeBits s.cause }

/-- The `rxSopLatency` events. -/
def rxSopLatencyCovs (r : RxStep) : List LatencyCov :=
  r.checks.sopLatency.map fun (q, d) => { port := q, cycles := d }

/-- D11 to D16 for one cycle. -/
def rxStep (p : Params) (cfg : List PortCfg) (st : RxState) (i : RxIn) : RxStep :=
  let pre := st
  let st := rxEnablePhase p cfg st
  let gapOk := prxGapOk p cfg st i
  let invalid := (st.ports.getD i.slot {}).invalid
  let (st, fr) := prxPhase p cfg i.cycle st i.prx
  let (st, rateOk) := a5Phase p cfg i.cycle i.slot st fr
  let prxCov := prxCycleCov p cfg i invalid fr
  let st := invalidPhase p st i
  let st := slotPhase p cfg st i.cycle i.slot
  let (st, ck) := rxcPhase p cfg i.cycle st i.rxc i.rxcPort i.rxcContig
  let enableOk := rxEnableOk p cfg pre st
  let (st, statMatch) := rxStatPhase p st i.stat
  let (st, errMatch) := rxErrPhase p st i.errEvents i.errCoreEvents
  let st := rxResetPhase p cfg st
  { next := st
    checks := { ck with statOk := i.statOk, statMatch, prxGapOk := gapOk, rateOk
                        bucket := (List.range p.MAX_PORTS).map fun q => (st.ports.getD q {}).bktLevel p
                        enableOk, errOk := i.errOk, errMatch, ends := fr.ends, prxCov } }

/-! ## Waveform debug rows `rxcPair` and `prxBucket` (display only) -/

/-- The `rxcPair` row (spec <d16>, <sig-rxc-port>): `prx@t D=d {d, ...}`, the
IF-PRX cycle the cycle's beat pairs with under the smallest live delay d, and
every delay still alive; `none` once none is. -/
def pairRow (ck : RxChecks) : String :=
  let ds := "{" ++ ",".intercalate (ck.cands.map toString) ++ "}"
  match ck.cands.head?, ck.pairCycle with
  | none, _ => "none"
  | some d, some t => s!"prx@{t} D={d} {ds}"
  | some d, none => s!"D={d} {ds}"

/-- The `prxBucket` row (spec <a5>): the A5 bucket level of each port id in
bytes, `p0:128 p2:40`, ports at level 0 left out. -/
def bucketRow (ck : RxChecks) : String :=
  " ".intercalate (((List.range ck.bucket.length).zip ck.bucket).filterMap fun (q, b) =>
    if b == 0 then none else some s!"p{q}:{b}")

/-! ## Decoding the signals -/

/-- STAT-RX events and STAT-RXD records as their fields
(spec <stat-rx-statistics-events-from-rx-unpack>,
<stat-rxd-counts-of-frames-with-no-rxdesc>), and whether each names a port in
0..MAX_PORTS-1, with STAT-RXD counts at most OUT_N/2. -/
def rxStatOf (p : Params)
    (vld : BitVec statRxLanes) (port : Vector (BitVec portW) statRxLanes)
    (drop : BitVec statRxLanes) (len : Vector (BitVec lenW) statRxLanes)
    (mc bc ctl : BitVec statRxLanes) (cause : Vector (BitVec causeW) statRxLanes)
    (oor : BitVec statRxLanes)
    (dVld : Bool) (dPort : BitVec portW) (nRunt nDis nLost : BitVec rxdCountW) :
    List RxStatEvent × Bool :=
  let rx := (List.range statRxLanes).filterMap fun i =>
    if vld.getLsbD i then
      some { port := (lane port i).toNat
             rx := some { drop := drop.getLsbD i, len := (lane len i).toNat, mc := mc.getLsbD i
                          bc := bc.getLsbD i, ctl := ctl.getLsbD i, cause := causesOf (lane cause i)
                          oor := oor.getLsbD i } }
    else none
  let rxd : List RxStatEvent :=
    if dVld then
      [{ port := dPort.toNat, rxd := some { nRunt := nRunt.toNat, nDis := nDis.toNat, nLost := nLost.toNat } }]
    else []
  let all := rx ++ rxd
  let bound := p.OUT_N / 2
  (all, all.all (·.port < p.MAX_PORTS) &&
    (!dVld || (nRunt.toNat ≤ bound && nDis.toNat ≤ bound && nLost.toNat ≤ bound)))

/-- ERR-RX events with a code, rx_unpack's lanes and mac_core's lane, and
whether every valid lane is legal: a port in 0..MAX_PORTS-1; rx_unpack's codes
are cause bits and RX_RUNT, mac_core's RX_RUNT, RXDATA_OVF and RXDESC_OVF
(spec <err-tx-and-err-rx-error-events-to-csr-mo>). -/
def rxErrOf (p : Params) (vld : BitVec errRxLanes) (port : Vector (BitVec portW) errRxLanes)
    (code : Vector (BitVec errRxW) errRxLanes) (cVld : Bool) (cPort : BitVec portW)
    (cCode : BitVec errRxW) :
    List (Nat × List ErrRxCode) × List (Nat × List ErrRxCode) × Bool :=
  let ev := (List.range errRxLanes).filterMap fun i =>
    if vld.getLsbD i then some ((lane port i).toNat, errRxCodesOf (lane code i)) else none
  let core := if cVld then [(cPort.toNat, errRxCodesOf cCode)] else []
  let ok := (ev ++ core).all (·.1 < p.MAX_PORTS) &&
    ev.all (·.2.all (·.bit ≤ ErrRxCode.RX_RUNT.bit)) &&
    core.all (·.2.all (ErrRxCode.RX_RUNT.bit ≤ ·.bit))
  (ev.filter (!·.2.isEmpty), core.filter (!·.2.isEmpty), ok)

/-! ## Waveform rendering

A step's next state is the `rx` state row of the following cycle, so the
`rxStep` row shows only the cycle's checks; this keeps example waveforms half
the size. -/

section
/-- Coverage codes in the checks show as numbers. -/
local instance rxCovBitVecJson {n : Nat} : Lean.ToJson (BitVec n) := ⟨fun v => Lean.toJson v.toNat⟩

deriving instance Lean.ToJson for Cause, RxPkt, RxcPkt, RxEndCov, PrxCycleCov, RxChecks
end

instance (priority := high) : Lean.ToJson RxStep :=
  ⟨fun s => Lean.Json.mkObj [("checks", Lean.toJson s.checks)]⟩

end mac_top_pack_unpack_pilot.spec.formal
