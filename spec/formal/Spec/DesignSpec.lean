import mac_top_pack_unpack_pilot.spec.formal.Spec.Tx
import mac_top_pack_unpack_pilot.spec.formal.Spec.Rx
import Vera2.Design.Check

/-!
# Pilot B: MAC top level, design specification

The contract of the MAC boundary on one clock (clk_txc = clk_core, spec <a3>)
with both resets as inputs (Step 0), formalizing spec rev 641 (errata E1 to E4
are in its text). The two global resets are asserted together and deassert in
the same cycle (A3, the global assumption `resetsTogether`). The operational
domain runs while both resets are deasserted; each operational stretch starts
the TX and RX models from their initial state, so every "after the global
reset" of the spec counts from a stretch's first cycle.

- `cfg`, `txIn` and `rxIn` decode the signals of one cycle.
- The `tx` and `rx` states are the models of `Tx` and `Rx`, one step per
  cycle. The `txStep` and `rxStep` wires give that step's verdicts.
- Guarantees, judged at the pins against the top-level requirements only
  (REQ-TOP, REQ-PTX, REQ-RAM, D1 to D16): IF-PTX answers and ports every cycle
  (D10, REQ-PTX-001, REQ-TOP-015), IF-RAM writes and reads (REQ-RAM-001 to
  005), IF-PTX columns, gaps and frames (D4 to D9, REQ-TOP-001, 002, 003, 005,
  006, 007, REQ-PTX-003), IF-RXC beats, ports and packets (D16, REQ-TOP-008,
  010, 015), RX delivery in time (REQ-TOP-018), INT_DROP never set
  (REQ-TOP-009), and the STAT and ERR events matched event by event with the
  model's (spec <statistics>, <check-error-events>). REQ-PCK-007's overflow
  beat is the first beat that does not fit by the occupancy at the IF-RAM pins
  (E4); no beat that fits is dropped, on any trace.
- Block requirements (REQ-PCK, REQ-UPK) are not top-level clauses: the 1-cycle
  write (REQ-PCK-005), txc_bp off while disabled (REQ-PCK-006), the segment
  handout rule (REQ-UPK-005, 008, 009; D16 leaves the handout to the design
  within REQ-TOP-010 and REQ-TOP-018, spec <d16>) and the descriptor rules are
  Step 1 obligations (impact_rev615.md section 4). P4 (round trip) is judged by
  the round-trip script on paired runs, not by a clause.
- Assumptions: A1, A2 (the beats fit less one segment of headroom; the xoff and
  xon rules in the port map), A3 (the global resets together), A4 (request
  rate, ptx_req_port every cycle), A5
  (port ranges and rates, the unowned-slot rule, every owned slot valid inside
  a frame, the rate bucket), A7, and A8 (fields change only while disabled, in
  both directions for cfg_port_speed and cfg_max_pkt_bytes; enables change only
  on a drained port, never during a frame of the port).
- REQ-TOP-004 (line rate) and the latencies (REQ-TOP-013, 014) are trackers,
  not clauses: the events give frames started and extra idle columns per
  IF-PTX answer, each IF-RXC beat's delay from its IF-PRX cycle, and
  transaction starts.
- The waveform debug rows (`ptxCols`, `prxCols`, `ptxFrames`, `prxFrames`,
  `txcSegs`, `rxcSegs`, `rxcPair`, `prxBucket`) and their `dbg` state are
  display only: no clause reads them.
-/

namespace mac_top_pack_unpack_pilot.spec.formal

/-- The legal builds (spec <build-parameters>, <conv-build>): a build is one
choice of SEG_W, with NUM_SEG following, and every other parameter at its
fixed Pilot B value; the widths given as parameters fit what they carry. -/
def ParamsWellFormed (p : Params) : Prop :=
  -- AGG_BW 1.6T: 8 calendar slots and port ids, each fitting PW bits
  -- (<param-agg-bw>, <param-max-ports>, <build-parameters-p1>).
  p.MAX_PORTS = 8 ∧ p.MAX_PORTS ≤ 2 ^ portW ∧
  -- OUT_N is 16 in Pilot B (<param-out-n>).
  p.OUT_N = 16 ∧
  -- NUM_SEG by SEG_W: 6 at 4 words, 4 at 8, 2 at 16, so IN_W is 24, 32 or 32
  -- (<param-num-seg>, <conv-build>, <build-matrix>).
  ((p.SEG_W = 4 ∧ p.NUM_SEG = 6) ∨ (p.SEG_W = 8 ∧ p.NUM_SEG = 4) ∨
    (p.SEG_W = 16 ∧ p.NUM_SEG = 2)) ∧
  -- EOP_BYTES_W = log2(8 × SEG_W) (<sig-txc-eop-bytes>).
  2 ^ p.EOP_BYTES_W = wordBytes * p.SEG_W ∧
  -- FCS_PRESENT = 1 (<param-fcs-present>).
  p.FCS_PRESENT = 1 ∧
  -- MAX_PKT_BYTES = 9216 (<param-max-pkt-bytes>); a forced end's length,
  -- up to MAX_PKT_BYTES + 8 × SEG_W, fits a len field
  -- (<stat-tx-statistics-events-from-tx-pack-t>).
  p.MAX_PKT_BYTES = 9216 ∧ p.MAX_PKT_BYTES + p.segBytes < 2 ^ lenW ∧
  -- TX_DF_DEPTH = 256 rows (<param-tx-df-depth>), AW = log2(TX_DF_DEPTH)
  -- (<build-parameters-p1>).
  p.TX_DF_DEPTH = 256 ∧ p.AW = 8 ∧
  -- BANK_W = ceil(log2(IN_W)) (<err-tx-and-err-rx-error-events-to-csr-mo>).
  p.IN_W ≤ 2 ^ p.BANK_W ∧ 2 ^ p.BANK_W < 2 * p.IN_W ∧
  -- A word count of the whole buffer fits a cfg word-count field.
  p.bufWords < 2 ^ cfgWordsW ∧
  -- TX_DF_MEM_RD_LAT = 1 (<param-tx-df-mem-rd-lat>).
  p.TX_DF_MEM_RD_LAT = 1 ∧
  -- RX_FIFO_DEPTH_MAX = 1 + min(MAX_PORTS - 1, 3) (<param-rx-fifo-depth>).
  p.RX_FIFO_DEPTH_MAX = 1 + min (p.MAX_PORTS - 1) 3 ∧
  -- PCS_RTN_DLY = 7 (<param-pcs-rtn-dly>), MC_LIST_N = 8 (<param-mc-list-n>).
  p.PCS_RTN_DLY = 7 ∧ p.MC_LIST_N = 8

instance (p : Params) : Decidable (ParamsWellFormed p) := by
  unfold ParamsWellFormed; infer_instance

/-- The pilot build is legal. -/
example : ParamsWellFormed defaultParams := by decide

/-! ## Clause predicates -/

section Predicates

variable {N : Nat}

/-- The value one cycle before, if the cycle is not the first. -/
def prevAt? {α : Type} (t : Temporal.Trace N α) (n : Fin N) : Option α :=
  if n.val = 0 then none else traceAt? t (n.val - 1)

/-- D10, REQ-PTX-001, REQ-TOP-015 (spec <d10>, <req-ptx-001>, <req-top-015>,
<sig-ptx-vld>, <sig-ptx-port>): on every cycle t >= PCS_RTN_DLY of the
stretch, ptx_port is ptx_req_port of t - PCS_RTN_DLY, whatever ptx_vld; a
request then is answered with ptx_vld = 1 unless its port is in reset (A8),
and no request, no answer. REQ-TOP-015: port ids are don't-care only "in the
first PCS_RTN_DLY cycles (ptx_port) ... after the global reset", and a stretch
starts at the global reset's deassertion (both resets, A3), so only the
stretch's first PCS_RTN_DLY cycles are exempt; cfg_port_rst exempts only the
answer's ptx_vld of a port in reset, never ptx_port. -/
def ptxAnswersOk (p : Params) (cfg : Temporal.Trace N (List PortCfg))
    (reqVld : Temporal.Trace N Bool) (reqPort : Temporal.Trace N (BitVec portW))
    (vld : Temporal.Trace N Bool) (port : Temporal.Trace N (BitVec portW)) (n : Fin N) : Bool :=
  if p.PCS_RTN_DLY ≤ n.val then
    let m : Fin N := ⟨n.val - p.PCS_RTN_DLY, Nat.lt_of_le_of_lt (Nat.sub_le _ _) n.isLt⟩
    let q := reqPort m
    port n == q &&
      (if !reqVld m then !vld n
       else p.MAX_PORTS ≤ q.toNat || (cfgAt (cfg n) q.toNat).rst || vld n)
  else true

/-- A4, A5: the cycles of the last MAX_PORTS, this one included, that are valid
for the port this cycle names. -/
def windowCount (p : Params) (vld : Temporal.Trace N Bool) (port : Temporal.Trace N (BitVec portW))
    (n : Fin N) : Nat :=
  (List.range p.MAX_PORTS).countP fun j =>
    j ≤ n.val && (traceAt? vld (n.val - j)).getD false && traceAt? port (n.val - j) == some (port n)

/-- A4, A5: a valid cycle names a port id in 0..MAX_PORTS-1, and a k × 200G port
has at most k valid cycles in any MAX_PORTS. Slot positions are not checked. -/
def calendarRateOk (p : Params) (cfg : Temporal.Trace N (List PortCfg))
    (vld : Temporal.Trace N Bool) (port : Temporal.Trace N (BitVec portW)) (n : Fin N) : Bool :=
  !vld n || ((port n).toNat < p.MAX_PORTS &&
    windowCount p vld port n ≤ 2 ^ (cfgAt (cfg n) (port n).toNat).speed)

/-- REQ-TOP-009: no INT_DROP on IF-RXC or STAT-RX, and no packet lost on
STAT-RXD. -/
def noIntDropOk (p : Params)
    (rxcVld : Temporal.Trace N Bool) (segVld eop : Temporal.Trace N (BitVec p.NUM_SEG))
    (cause : Temporal.Trace N (Vector (BitVec causeW) p.NUM_SEG))
    (statVld : Temporal.Trace N (BitVec statRxLanes))
    (statCause : Temporal.Trace N (Vector (BitVec causeW) statRxLanes))
    (rxdVld : Temporal.Trace N Bool) (nLost : Temporal.Trace N (BitVec rxdCountW))
    (n : Fin N) : Bool :=
  (!rxcVld n || (List.range p.NUM_SEG).all fun s =>
      !((segVld n).getLsbD s && (eop n).getLsbD s) || !(lane (cause n) s).getLsbD Cause.INT_DROP.bit) &&
    (List.range statRxLanes).all (fun i =>
      !(statVld n).getLsbD i || !(lane (statCause n) i).getLsbD Cause.INT_DROP.bit) &&
    (!rxdVld n || nLost n == 0)

/-- A calendar slot's port id (spec <sig-prx-port>, <sig-ptx-req-port>,
<a4>, <a5>, <conv-port-map>): it names a port of the port map or an id outside
the map, never an id inside a map port's range (ids p+1..p+k-1 of a k × 200G
port at p, outside the map, spec <d1>), and a slot naming an id outside the
map (an unowned slot) is invalid: prx_vld = 0 on IF-PRX, no request on IF-PTX.
A port of the map owns its slots whatever its enables, so a TX request for a
TX-disabled port of the map is legal (answered with idle columns,
REQ-TOP-007). -/
def slotPortOk (p : Params) (cfg : List PortCfg) (vld : Bool) (port : Nat) : Bool :=
  if idUsed p cfg port then port < p.MAX_PORTS && (cfgAt cfg port).inMap else !vld

/-- A8 (spec <a8>, <configuration-p1>): a field changes only while its port is
disabled in the direction it affects, and in both directions for
cfg_port_speed and cfg_max_pkt_bytes, which affect both. cfg_addr_check_en,
cfg_drop_bad_sfd and cfg_drop_ctl are RX fields (spec <cfg-addr-check-en>,
<cfg-drop-bad-sfd>, <cfg-drop-ctl>). A port joins or leaves the port map, or
changes speed, only while disabled in both directions (spec <a8>, <a4>,
<conv-port-map>). -/
def PortCfg.changeOk (a b : PortCfg) : Bool :=
  let txQuiet := !a.enTx && !b.enTx
  let rxQuiet := !a.enRx && !b.enRx
  (txQuiet || (a.base == b.base && a.size == b.size && a.thres == b.thres &&
      a.xoff == b.xoff && a.xon == b.xon)) &&
    (rxQuiet || (a.macSa == b.macSa && a.promisc == b.promisc && a.mcRxEn == b.mcRxEn &&
      a.mcList == b.mcList && a.addrCheckEn == b.addrCheckEn && a.dropBadSfd == b.dropBadSfd &&
      a.dropCtl == b.dropCtl)) &&
    ((txQuiet && rxQuiet) || (a.maxLen == b.maxLen && a.speed == b.speed && a.inMap == b.inMap))

def configStaticOk (p : Params) (cfg : Temporal.Trace N (List PortCfg)) (n : Fin N) : Bool :=
  (prevAt? cfg n).all fun prev =>
    (List.range p.MAX_PORTS).all fun q => (cfgAt prev q).changeOk (cfgAt (cfg n) q)

/-- A2: N = R + D_BP + 1, the clk_txc cycles from a read that takes occupancy
below cfg_bp_xon_thres to the client's next beat being written. -/
abbrev Params.bpN (p : Params) : Nat := p.R + p.D_BP + 1

/-- A2's xon rule for a k × 200G port: OUT_N × (1 + min(N, k × ceil(N /
MAX_PORTS))) words, enough for its reads until the client's next beat is
written. -/
def xonMin (p : Params) (k : Nat) : Nat :=
  p.OUT_N * (1 + min p.bpN (k * ((p.bpN + p.MAX_PORTS - 1) / p.MAX_PORTS)))

/-- A8 and section 2 (spec <a8>, <configuration-p2>, <conv-port-map>,
<cfg-port-speed>): the ports of the port map (`PortCfg.inMap`, with their
cfg_port_speed) form a legal port map, aligned, not overlapping and within
AGG_BW; every enabled port is a port of the map; and the enabled ports' fields
are in their legal ranges
(Configuration table; cfg_bp_xoff_thres and cfg_bp_xon_thres in 1..region
words - SEG_W, spec <cfg-bp-xoff-thres-cfg-bp-xon-thres>). A2 for each port enabled in TX
(spec <a2>): cfg_bp_xoff_thres - 1 + (R + D_BP) × IN_W <= cfg_tx_df_size ×
IN_W - SEG_W, which leaves the region's one segment of headroom free
(REQ-PCK-007), and cfg_bp_xon_thres at least `xonMin`. -/
def portMapOk (p : Params) (cfg : List PortCfg) : Bool :=
  let c := cfgAt cfg
  let k := fun q => 2 ^ (c q).speed
  let ids := (List.range p.MAX_PORTS).filter fun q => (c q).enTx || (c q).enRx
  let mapIds := (List.range p.MAX_PORTS).filter fun q => (c q).inMap
  let txIds := ids.filter fun q => (c q).enTx
  let rxIds := ids.filter fun q => (c q).enRx
  ids.all (fun q => (c q).inMap) &&
    mapIds.all (fun q => q % k q == 0 && q + k q ≤ p.MAX_PORTS) &&
    (mapIds.map k).sum ≤ p.MAX_PORTS &&
    mapIds.all (fun q => mapIds.all fun q' => q == q' || q + k q ≤ q' || q' + k q' ≤ q) &&
    ids.all (fun q => 1518 ≤ (c q).maxLen && (c q).maxLen ≤ p.MAX_PKT_BYTES) &&
    txIds.all (fun q =>
      1 ≤ (c q).size && (c q).base + (c q).size ≤ p.TX_DF_DEPTH &&
        (c q).thres * (8 * p.SEG_W) < p.MAX_PKT_BYTES + 8 * p.SEG_W &&
        (c q).thres * p.SEG_W ≤ (c q).xoff &&
        1 ≤ (c q).xon && (c q).xon < (c q).xoff && (c q).xoff + p.SEG_W ≤ (c q).regionWords p &&
        (c q).xoff - 1 + (p.R + p.D_BP) * p.IN_W + p.SEG_W ≤ (c q).regionWords p &&
        xonMin p (k q) ≤ (c q).xon) &&
    txIds.all (fun q => txIds.all fun q' =>
      q == q' || (c q).base + (c q).size ≤ (c q').base || (c q').base + (c q').size ≤ (c q).base) &&
    rxIds.all (fun q =>
      !isGroupMac (c q).macSa && (c q).macSa != 0 && (c q).mcList.all isGroupMac)

/-- D16 and REQ-TOP-015 (spec <d16>, <req-top-015>): a cycle with rxc_vld = 1
carries at least one valid segment; a beat with none is driven with
rxc_vld = 0. -/
def rxcVldOk (p : Params) (vld : Bool) (segVld : BitVec p.NUM_SEG) : Bool :=
  !vld || segVld != 0

end Predicates

/-! ## Coverage observations at the boundary

The payloads of the exported coverage events the boundary monitor marks, from
the configuration, the RX calendar and the STAT and ERR pins of one cycle. -/

section Coverage

/-- The ports of the port map, with their speed codes, port id order
(spec <port-map-matrix>, <conv-port-map>). -/
def enabledPorts (p : Params) (cfg : List PortCfg) : List (Nat × Nat) :=
  (List.range p.MAX_PORTS).filterMap fun q =>
    let c := cfgAt cfg q
    if c.inMap then some (q, c.speed) else none

/-- `CfgMapCov.shape`: 4 n + s for n ports all of speed code s, 40 for PM-MIX
(800G at 0, 400G at 4, 200G at 6 and 7), 41 for another mix, 0 for none. -/
def mapShape (p : Params) (cfg : List PortCfg) : Nat :=
  let ps := enabledPorts p cfg
  match ps with
  | [] => 0
  | (_, s) :: _ =>
    if ps.all (·.2 == s) then 4 * ps.length + s
    else if ps == [(0, 2), (4, 1), (6, 0), (7, 0)] then 40
    else 41

def cfgMapCov (p : Params) (cfg : List PortCfg) : CfgMapCov :=
  let c := cfgAt cfg
  let qs := List.range p.MAX_PORTS
  { ports := (enabledPorts p cfg).length, txPorts := qs.countP fun q => (c q).enTx
    rxPorts := qs.countP fun q => (c q).enRx, shape := mapShape p cfg, r := p.R }

/-- The `cfgMap` event: at the stretch's first cycle (no previous
configuration), and whenever an enable, a speed or the port map changes. -/
def cfgMapOf (p : Params) (prev : Option (List PortCfg)) (cfg : List PortCfg) : Option CfgMapCov :=
  let key := fun (c : List PortCfg) =>
    (List.range p.MAX_PORTS).map fun q =>
      ((cfgAt c q).enTx, (cfgAt c q).enRx, (cfgAt c q).speed, (cfgAt c q).inMap)
  match prev with
  | some pr => if key pr == key cfg then none else some (cfgMapCov p cfg)
  | none => some (cfgMapCov p cfg)

/-- The `cfgChange` event of port q: its enables changed since the cycle
before. -/
def cfgChangeOf (prev : Option (List PortCfg)) (cfg : List PortCfg) (q : Nat) : Option CfgChangeCov :=
  prev.bind fun pr =>
    let a := cfgAt pr q
    let b := cfgAt cfg q
    if a.enTx == b.enTx && a.enRx == b.enRx then none
    else
      let s := if b.enTx || b.enRx then b.speed else a.speed
      let on := fun (x : Bool) => if x then 1 + s else 0
      some { speed := BitVec.ofNat speedW s
             txAdded := !a.enTx && b.enTx, txRemoved := a.enTx && !b.enTx
             rxAdded := !a.enRx && b.enRx, rxRemoved := a.enRx && !b.enRx
             txAddedSpeed := on (!a.enTx && b.enTx), txRemovedSpeed := on (a.enTx && !b.enTx)
             rxAddedSpeed := on (!a.enRx && b.enRx), rxRemovedSpeed := on (a.enRx && !b.enRx) }

/-- The `bpChange` event of port q: txc_bp[q] differs from the cycle before. -/
def bpChangeOf {n : Nat} (cfg : List PortCfg) (prev : Option (BitVec n)) (bp : BitVec n) (q : Nat) :
    Option BpCov :=
  prev.bind fun pb =>
    if pb.getLsbD q == bp.getLsbD q then none else
    let s := (cfgAt cfg q).speed
    let rise := bp.getLsbD q
    some { speed := BitVec.ofNat speedW s, rise
           riseSpeed := if rise then 1 + s else 0, fallSpeed := if rise then 0 else 1 + s }

/-- A port's slots in a calendar window (positions 0..MAX_PORTS-1) are evenly
spaced. -/
def interleavedSlots (m : Nat) (pos : List Nat) : Bool :=
  let k := pos.length
  k > 0 && m % k == 0 && pos.all fun j => pos.contains ((j + m / k) % m)

/-- They are consecutive, cyclically. -/
def clusteredSlots (m : Nat) (pos : List Nat) : Bool :=
  let k := pos.length
  k > 0 && (List.range m).any fun r => (List.range k).all fun j => pos.contains ((r + j) % m)

/-- `CalendarCov` of a window of MAX_PORTS prx_port values, the first at a
cycle that is a multiple of MAX_PORTS. -/
def calendarCov (p : Params) (cfg : List PortCfg) (window : List Nat) : CalendarCov :=
  let m := p.MAX_PORTS
  let ps := enabledPorts p cfg
  let posOf := fun (q : Nat) => (List.range window.length).filter fun j => window.getD j m == q
  let multi := ps.filter fun (_, s) => 1 < 2 ^ s && 2 ^ s < m
  let placement :=
    if multi.isEmpty then 3
    else if multi.all (fun (q, s) => (posOf q).length == 2 ^ s && interleavedSlots m (posOf q)) then 0
    else if multi.all (fun (q, s) => (posOf q).length == 2 ^ s && clusteredSlots m (posOf q)) then 1
    else 2
  let slot200 := match ps with
    | [(q, 0)] => ((posOf q).head?).getD m
    | _ => m
  { shape := mapShape p cfg, placement, slot200 }

/-- The `calendar` event at cycle n: once every MAX_PORTS cycles, over the
prx_port values of the last MAX_PORTS cycles. `back j` is prx_port j cycles
before n. -/
def calendarOf (p : Params) (cfg : List PortCfg) (n : Nat) (back : Nat → Option (BitVec portW)) :
    Option CalendarCov :=
  let m := p.MAX_PORTS
  if m == 0 || (n + 1) % m != 0 then none else
  let w := (List.range m).reverse.map fun j => back j
  if w.all Option.isSome then some (calendarCov p cfg (w.map fun x => (x.getD 0).toNat)) else none

/-- STAT-TX write-side lane j. -/
def statTxwOf (vld : BitVec statTxWrLanes) (port : Vector (BitVec portW) statTxWrLanes)
    (kind : Vector (BitVec 3) statTxWrLanes) (j : Nat) : Option StatTxCov :=
  if vld.getLsbD j then some { port := lane port j, kind := lane kind j } else none

/-- STAT-TX read-side lane j. -/
def statTxrOf (vld : BitVec statTxRdLanes) (port : Vector (BitVec portW) statTxRdLanes)
    (kind : Vector (BitVec 2) statTxRdLanes) (mc bc : BitVec statTxRdLanes) (j : Nat) :
    Option StatTxCov :=
  if vld.getLsbD j then
    some { port := lane port j, kind := (lane kind j).setWidth 3, mc := mc.getLsbD j, bc := bc.getLsbD j }
  else none

def statRxdOf (vld : Bool) (port : BitVec portW) (nRunt nDis : BitVec rxdCountW) : Option StatRxdCov :=
  if vld then some { port, nRunt := nRunt.toNat, nDis := nDis.toNat } else none

def errTxOf (vld : Bool) (port : BitVec portW) (code : BitVec errTxW) : Option ErrTxCov :=
  if vld then some { port, code, codes := (errTxCodesOf code).length } else none

def errRxOf (vld : Bool) (port : BitVec portW) (code : BitVec errRxW) : Option ErrRxCov :=
  if vld then some { port, code, codes := (errRxCodesOf code).length } else none

/-- A PCS TX request j cycles before cycle n, if the stretch has that cycle. -/
def reqBack {N : Nat} (vld : Temporal.Trace N Bool) (port : Temporal.Trace N (BitVec portW))
    (n : Fin N) (j : Nat) : Option (Bool × BitVec portW) :=
  if j ≤ n.val then
    match traceAt? vld (n.val - j), traceAt? port (n.val - j) with
    | some v, some q => some (v, q)
    | _, _ => none
  else none

end Coverage

/-! ## Wires -/

def Wires.Field.definition : (field : Wires.Field) →
    Vera.Design.WireDefinition Params Domain Signals Wires Events State
      (Vera.Design.WiresInterface.field field)
  | .operationalActive =>
      { domain := .global
        reads := { signals := [.rst_txc_n, .rst_core_n] }
        compute := fun _ r n => r.signal .rst_txc_n n && r.signal .rst_core_n n }
  | .resetActive =>
      { domain := .global
        reads := { signals := [.rst_txc_n, .rst_core_n] }
        compute := fun _ r n => !(r.signal .rst_txc_n n && r.signal .rst_core_n n) }
  | .cfg =>
      { domain := .operational
        reads := { signals := [.cfg_port_en_tx, .cfg_port_en_rx, .cfg_port_rst, .cfg_port_speed,
          .cfg_tx_df_base, .cfg_tx_df_size, .cfg_stream_thres, .cfg_bp_xoff_thres,
          .cfg_bp_xon_thres, .cfg_max_pkt_bytes, .cfg_mac_sa, .cfg_promisc, .cfg_mc_rx_en,
          .cfg_mc_list_vld, .cfg_mc_list_addr, .cfg_addr_check_en, .cfg_drop_bad_sfd,
          .cfg_drop_ctl, .pcs_map_member] }
        compute := fun p r n => (List.finRange p.MAX_PORTS).map fun q =>
          let vld := r.signal .cfg_mc_list_vld q n
          let addr := r.signal .cfg_mc_list_addr q n
          { enTx := r.signal .cfg_port_en_tx q n
            enRx := r.signal .cfg_port_en_rx q n
            rst := r.signal .cfg_port_rst q n
            speed := (r.signal .cfg_port_speed q n).toNat
            base := (r.signal .cfg_tx_df_base q n).toNat
            size := (r.signal .cfg_tx_df_size q n).toNat
            thres := (r.signal .cfg_stream_thres q n).toNat
            xoff := (r.signal .cfg_bp_xoff_thres q n).toNat
            xon := (r.signal .cfg_bp_xon_thres q n).toNat
            maxLen := (r.signal .cfg_max_pkt_bytes q n).toNat
            macSa := r.signal .cfg_mac_sa q n
            promisc := r.signal .cfg_promisc q n
            mcRxEn := r.signal .cfg_mc_rx_en q n
            mcList := (List.range p.MC_LIST_N).filterMap fun i =>
              if vld.getLsbD i then some (lane addr i) else none
            addrCheckEn := r.signal .cfg_addr_check_en q n
            dropBadSfd := r.signal .cfg_drop_bad_sfd q n
            dropCtl := r.signal .cfg_drop_ctl q n
            inMap := r.signal .pcs_map_member q n } }
  | .txIn =>
      { domain := .operational
        reads := { signals := [.txc_vld, .txc_port, .txc_seg_vld, .txc_sop, .txc_eop,
          .txc_eop_bytes, .txc_fcs_ctrl, .txc_data, .ram_we, .ram_waddr, .ram_wdata, .ram_re,
          .ram_raddr, .ram_rdata, .ram_uerr, .ptx_vld, .ptx_port, .ptx_d, .ptx_c,
          .stat_txw_vld, .stat_txw_port, .stat_txw_kind, .stat_txw_len, .stat_txw_mc,
          .stat_txw_bc, .stat_txr_vld, .stat_txr_port, .stat_txr_kind, .stat_txr_len,
          .stat_txr_mc, .stat_txr_bc, .txc_bp, .err_txw_vld, .err_txw_port, .err_txw_code,
          .err_txr_vld, .err_txr_port, .err_txr_code, .err_txr_addr] }
        compute := fun p r n =>
          let (stat, statOk) := txStatOf p (r.signal .stat_txw_vld n) (r.signal .stat_txw_port n)
            (r.signal .stat_txw_kind n) (r.signal .stat_txw_len n) (r.signal .stat_txw_mc n)
            (r.signal .stat_txw_bc n) (r.signal .stat_txr_vld n) (r.signal .stat_txr_port n)
            (r.signal .stat_txr_kind n) (r.signal .stat_txr_len n) (r.signal .stat_txr_mc n)
            (r.signal .stat_txr_bc n)
          let txcEop := if r.signal .txc_vld n then r.signal .txc_seg_vld n &&& r.signal .txc_eop n else 0
          let (errwEvents, errrEvents, errOk) := txErrOf p (r.signal .err_txw_vld n)
            (r.signal .err_txw_port n) (r.signal .err_txw_code n) (r.signal .err_txr_vld n)
            (r.signal .err_txr_port n) (r.signal .err_txr_code n) (r.signal .err_txr_addr n)
          { cycle := n.val
            errw := if r.signal .err_txw_vld n then [some (errTxCodesOf (r.signal .err_txw_code n))]
              else [none]
            errr := namedLanes (r.signal .err_txr_vld n) (r.signal .err_txr_code n) (some ∘ errTxCodesOf)
            errwEvents, errrEvents, errOk
            fcsCtrl := namedLanes txcEop (r.signal .txc_fcs_ctrl n) (some ∘ FcsCtrl.ofCode)
            txwKind := namedLanes (r.signal .stat_txw_vld n) (r.signal .stat_txw_kind n) TxWrKind.ofCode?
            txrKind := namedLanes (r.signal .stat_txr_vld n) (r.signal .stat_txr_kind n) TxRdKind.ofCode?
            beat :=
              if r.signal .txc_vld n then
                some (beatOf p (r.signal .txc_port n) (r.signal .txc_seg_vld n)
                  (r.signal .txc_sop n) (r.signal .txc_eop n) (r.signal .txc_eop_bytes n)
                  (r.signal .txc_fcs_ctrl n) (r.signal .txc_data n))
              else none
            writes := ramWrites p (r.signal .ram_we n) (r.signal .ram_waddr n) (r.signal .ram_wdata n)
            reads := ramReads p (r.signal .ram_re n) (r.signal .ram_raddr n)
            rdata := (r.signal .ram_rdata n).toList
            ruerr := (List.range p.IN_W).map (r.signal .ram_uerr n).getLsbD
            answer :=
              if r.signal .ptx_vld n then
                some ((r.signal .ptx_port n).toNat, columnsOf p (r.signal .ptx_d n) (r.signal .ptx_c n))
              else none
            bp := (List.range p.MAX_PORTS).map (r.signal .txc_bp n).getLsbD
            stat, statOk } }
  | .txStep =>
      { domain := .operational
        reads := { wires := [.cfg, .txIn], states := [.tx] }
        compute := fun p r n => formal.txStep p (r.wire .cfg n) ((r.state .tx).before n) (r.wire .txIn n) }
  | .rxIn =>
      { domain := .operational
        reads := { signals := [.prx_vld, .prx_port, .prx_d, .prx_c, .rxc_vld, .rxc_port,
          .rxc_seg_vld, .rxc_sop, .rxc_eop, .rxc_eop_bytes, .rxc_data, .rxc_eop_err,
          .rxc_err_cause, .stat_rx_vld, .stat_rx_port, .stat_rx_drop, .stat_rx_len, .stat_rx_mc,
          .stat_rx_bc, .stat_rx_ctl, .stat_rx_cause, .stat_rx_oor, .stat_rxd_vld, .stat_rxd_port,
          .stat_rxd_n_runt, .stat_rxd_n_dis, .stat_rxd_n_lost, .err_rx_vld, .err_rx_port,
          .err_rx_code, .err_core_vld, .err_core_port, .err_core_code] }
        compute := fun p r n =>
          let (segs, contig) := rxSegsOf p (r.signal .rxc_seg_vld n) (r.signal .rxc_sop n)
            (r.signal .rxc_eop n) (r.signal .rxc_eop_err n) (r.signal .rxc_eop_bytes n)
            (r.signal .rxc_err_cause n) (r.signal .rxc_data n)
          let (stat, statOk) := rxStatOf p (r.signal .stat_rx_vld n) (r.signal .stat_rx_port n)
            (r.signal .stat_rx_drop n) (r.signal .stat_rx_len n) (r.signal .stat_rx_mc n)
            (r.signal .stat_rx_bc n) (r.signal .stat_rx_ctl n) (r.signal .stat_rx_cause n)
            (r.signal .stat_rx_oor n) (r.signal .stat_rxd_vld n) (r.signal .stat_rxd_port n)
            (r.signal .stat_rxd_n_runt n) (r.signal .stat_rxd_n_dis n) (r.signal .stat_rxd_n_lost n)
          let vld := r.signal .rxc_vld n
          let rxcEop := if vld then r.signal .rxc_seg_vld n &&& r.signal .rxc_eop n else 0
          let (errEvents, errCoreEvents, errOk) := rxErrOf p (r.signal .err_rx_vld n)
            (r.signal .err_rx_port n) (r.signal .err_rx_code n) (r.signal .err_core_vld n)
            (r.signal .err_core_port n) (r.signal .err_core_code n)
          { cycle := n.val
            err := namedLanes (r.signal .err_rx_vld n) (r.signal .err_rx_code n) (some ∘ errRxCodesOf)
            errCore := if r.signal .err_core_vld n then [some (errRxCodesOf (r.signal .err_core_code n))]
              else [none]
            errEvents, errCoreEvents, errOk
            rxcCause := namedLanes rxcEop (r.signal .rxc_err_cause n) (some ∘ causesOf)
            statCause := namedLanes (r.signal .stat_rx_vld n) (r.signal .stat_rx_cause n) (some ∘ causesOf)
            slot := (r.signal .prx_port n).toNat
            prx :=
              if r.signal .prx_vld n then
                some ((r.signal .prx_port n).toNat, columnsOf p (r.signal .prx_d n) (r.signal .prx_c n))
              else none
            rxc := if vld then some ((r.signal .rxc_port n).toNat, segs) else none
            rxcPort := (r.signal .rxc_port n).toNat
            rxcContig := !vld || contig
            stat, statOk } }
  | .rxStep =>
      { domain := .operational
        reads := { wires := [.cfg, .rxIn], states := [.rx] }
        compute := fun p r n => formal.rxStep p (r.wire .cfg n) ((r.state .rx).before n) (r.wire .rxIn n) }
  | .ptxCols =>
      { domain := .operational
        reads := { signals := [.ptx_vld, .ptx_port, .ptx_d, .ptx_c] }
        compute := fun p r n =>
          colsRow ((cycleCols p (r.signal .ptx_vld n) (r.signal .ptx_port n) (r.signal .ptx_d n)
            (r.signal .ptx_c n)).map (·.2)) }
  | .prxCols =>
      { domain := .operational
        reads := { signals := [.prx_vld, .prx_port, .prx_d, .prx_c] }
        compute := fun p r n =>
          colsRow ((cycleCols p (r.signal .prx_vld n) (r.signal .prx_port n) (r.signal .prx_d n)
            (r.signal .prx_c n)).map (·.2)) }
  | .ptxFrames =>
      { domain := .operational
        reads := { signals := [.ptx_vld, .ptx_port, .ptx_d, .ptx_c], states := [.dbg] }
        compute := fun p r n =>
          (framesStep ((r.state .dbg).before n).ptx (cycleCols p (r.signal .ptx_vld n)
            (r.signal .ptx_port n) (r.signal .ptx_d n) (r.signal .ptx_c n))).2 }
  | .prxFrames =>
      { domain := .operational
        reads := { signals := [.prx_vld, .prx_port, .prx_d, .prx_c], states := [.dbg] }
        compute := fun p r n =>
          (framesStep ((r.state .dbg).before n).prx (cycleCols p (r.signal .prx_vld n)
            (r.signal .prx_port n) (r.signal .prx_d n) (r.signal .prx_c n))).2 }
  | .txcSegs =>
      { domain := .operational
        reads := { signals := [.txc_vld, .txc_seg_vld, .txc_sop, .txc_eop, .txc_eop_bytes,
          .txc_fcs_ctrl] }
        compute := fun p r n =>
          segsRow p (r.signal .txc_vld n) (r.signal .txc_seg_vld n) (r.signal .txc_sop n)
            (r.signal .txc_eop n) (r.signal .txc_eop_bytes n) (some (r.signal .txc_fcs_ctrl n)) }
  | .rxcSegs =>
      { domain := .operational
        reads := { signals := [.rxc_vld, .rxc_seg_vld, .rxc_sop, .rxc_eop, .rxc_eop_bytes] }
        compute := fun p r n =>
          segsRow p (r.signal .rxc_vld n) (r.signal .rxc_seg_vld n) (r.signal .rxc_sop n)
            (r.signal .rxc_eop n) (r.signal .rxc_eop_bytes n) none }
  | .rxcPair =>
      { domain := .operational
        reads := { wires := [.rxStep] }
        compute := fun _ r n => pairRow (r.wire .rxStep n).checks }
  | .prxBucket =>
      { domain := .operational
        reads := { wires := [.rxStep] }
        compute := fun _ r n => bucketRow (r.wire .rxStep n).checks }

/-! ## Modeled state -/

def State.Field.definition : (field : State.Field) →
    Vera.Design.StateDefinition Params Domain Signals Wires Events State
      (Vera.Design.StateInterface.field field)
  | .tx =>
      { domain := .operational
        reads := { wires := [.cfg, .txIn] }
        Input := fun _ => List PortCfg × TxIn
        init := TxState.init
        step := fun p st i => (txStep p i.1 st i.2).next
        inputs := fun _ r n => (r.wire .cfg n, r.wire .txIn n) }
  | .rx =>
      { domain := .operational
        reads := { wires := [.cfg, .rxIn] }
        Input := fun _ => List PortCfg × RxIn
        init := RxState.init
        step := fun p st i => (rxStep p i.1 st i.2).next
        inputs := fun _ r n => (r.wire .cfg n, r.wire .rxIn n) }
  | .dbg =>
      { domain := .operational
        reads := { signals := [.ptx_vld, .ptx_port, .ptx_d, .ptx_c, .prx_vld, .prx_port, .prx_d,
          .prx_c] }
        Input := fun _ => Option (Nat × List Column) × Option (Nat × List Column)
        init := DbgState.init
        step := fun _ st i => st.step i.1 i.2
        inputs := fun p r n =>
          (cycleCols p (r.signal .ptx_vld n) (r.signal .ptx_port n) (r.signal .ptx_d n) (r.signal .ptx_c n),
           cycleCols p (r.signal .prx_vld n) (r.signal .prx_port n) (r.signal .prx_d n) (r.signal .prx_c n)) }

/-! ## Events -/

def Events.Field.definition : (field : Events.Field) →
    Vera.Design.EventDefinition Params Domain Signals Wires Events State
      (Vera.Design.EventsInterface.field field)
  | .txSop =>
      { domain := .operational
        reads := { signals := [.txc_vld, .txc_port, .txc_seg_vld, .txc_sop] }
        compute := fun _ r n =>
          if r.signal .txc_vld n && (r.signal .txc_sop n &&& r.signal .txc_seg_vld n) != 0 then
            some (r.signal .txc_port n)
          else none }
  | .ptxStart =>
      { domain := .operational
        reads := { signals := [.ptx_vld, .ptx_port, .ptx_d, .ptx_c] }
        compute := fun p r n =>
          if r.signal .ptx_vld n &&
              (columnsOf p (r.signal .ptx_d n) (r.signal .ptx_c n)).any isStartColumn then
            some (r.signal .ptx_port n)
          else none }
  | .prxStart =>
      { domain := .operational
        reads := { signals := [.prx_vld, .prx_port, .prx_d, .prx_c] }
        compute := fun p r n =>
          if r.signal .prx_vld n &&
              (columnsOf p (r.signal .prx_d n) (r.signal .prx_c n)).any
                (·.head?.any (·.isCtl Code.start)) then
            some (r.signal .prx_port n)
          else none }
  | .rxcSop =>
      { domain := .operational
        reads := { signals := [.rxc_vld, .rxc_port, .rxc_seg_vld, .rxc_sop] }
        compute := fun _ r n =>
          if r.signal .rxc_vld n && (r.signal .rxc_sop n &&& r.signal .rxc_seg_vld n) != 0 then
            some (r.signal .rxc_port n)
          else none }
  | .ptxSlot =>
      { domain := .operational
        reads := { wires := [.txIn, .txStep] }
        compute := fun _ r n =>
          let ck := (r.wire .txStep n).checks
          (r.wire .txIn n).answer.map fun (q, _) =>
            { port := q, starts := ck.starts, extraIdle := ck.extraIdle } }
  | .rxcSlot =>
      { domain := .operational
        reads := { wires := [.rxStep] }
        compute := fun _ r n =>
          (r.wire .rxStep n).checks.slotDelay.map fun (q, d) => { port := q, cycles := d } }
  -- ### Coverage
  | .txBeat =>
      { domain := .operational
        reads := { wires := [.cfg, .txIn] }
        compute := fun p r n => txBeatCov p (r.wire .cfg n) (r.wire .txIn n) }
  | .txEop =>
      { domain := .operational
        reads := { wires := [.txIn] }
        compute := fun p r j n => (txEopCovs p (r.wire .txIn n))[j.val]? }
  | .txFrame =>
      { domain := .operational
        reads := { wires := [.txStep] }
        compute := fun _ r j n => ((r.wire .txStep n).checks.frames.map (·.cov))[j.val]? }
  | .txStart =>
      { domain := .operational
        reads := { wires := [.txStep] }
        compute := fun _ r j n => (r.wire .txStep n).checks.startCov[j.val]? }
  | .ptxSkip =>
      { domain := .operational
        reads := { signals := [.ptx_req_vld, .ptx_req_port], wires := [.cfg], states := [.tx] }
        compute := fun p r n =>
          let back := reqBack (r.signal .ptx_req_vld) (r.signal .ptx_req_port) n
          ptxSkipOf p (r.wire .cfg n) n.val ((r.state .tx).before n) (back p.PCS_RTN_DLY)
            (back (p.PCS_RTN_DLY + p.MAX_PORTS)) }
  | .ptxAnswer =>
      { domain := .operational
        reads := { wires := [.cfg, .txIn, .txStep] }
        compute := fun p r n => ptxAnswerCov p (r.wire .cfg n) (r.wire .txIn n) (r.wire .txStep n) }
  | .rxEnd =>
      { domain := .operational
        reads := { wires := [.rxStep] }
        compute := fun _ r j n => (r.wire .rxStep n).checks.ends[j.val]? }
  | .prxCycle =>
      { domain := .operational
        reads := { wires := [.rxStep] }
        compute := fun _ r n => (r.wire .rxStep n).checks.prxCov }
  | .rxcBeat =>
      { domain := .operational
        reads := { wires := [.cfg, .rxIn, .rxStep] }
        compute := fun p r n => rxcBeatCov p (r.wire .cfg n) (r.wire .rxIn n) (r.wire .rxStep n) }
  | .rxcEop =>
      { domain := .operational
        reads := { wires := [.rxIn] }
        compute := fun p r j n => (rxcEopCovs p (r.wire .rxIn n))[j.val]? }
  | .rxSopLatency =>
      { domain := .operational
        reads := { wires := [.rxStep] }
        compute := fun _ r j n => (rxSopLatencyCovs (r.wire .rxStep n))[j.val]? }
  | .cfgMap =>
      { domain := .operational
        reads := { wires := [.cfg] }
        compute := fun p r n => cfgMapOf p (prevAt? (r.wire .cfg) n) (r.wire .cfg n) }
  | .calendar =>
      { domain := .operational
        reads := { signals := [.prx_port], wires := [.cfg] }
        compute := fun p r n =>
          calendarOf p (r.wire .cfg n) n.val fun j =>
            if j ≤ n.val then traceAt? (r.signal .prx_port) (n.val - j) else none }
  | .cfgChange =>
      { domain := .operational
        reads := { wires := [.cfg] }
        compute := fun _ r q n => cfgChangeOf (prevAt? (r.wire .cfg) n) (r.wire .cfg n) q.val }
  | .bpChange =>
      { domain := .operational
        reads := { signals := [.txc_bp], wires := [.cfg] }
        compute := fun _ r q n => bpChangeOf (r.wire .cfg n) (prevAt? (r.signal .txc_bp) n)
          (r.signal .txc_bp n) q.val }
  | .statTxw =>
      { domain := .operational
        reads := { signals := [.stat_txw_vld, .stat_txw_port, .stat_txw_kind] }
        compute := fun _ r j n =>
          statTxwOf (r.signal .stat_txw_vld n) (r.signal .stat_txw_port n) (r.signal .stat_txw_kind n) j.val }
  | .statTxr =>
      { domain := .operational
        reads := { signals := [.stat_txr_vld, .stat_txr_port, .stat_txr_kind, .stat_txr_mc, .stat_txr_bc] }
        compute := fun _ r j n =>
          statTxrOf (r.signal .stat_txr_vld n) (r.signal .stat_txr_port n) (r.signal .stat_txr_kind n)
            (r.signal .stat_txr_mc n) (r.signal .stat_txr_bc n) j.val }
  | .statRxd =>
      { domain := .operational
        reads := { signals := [.stat_rxd_vld, .stat_rxd_port, .stat_rxd_n_runt, .stat_rxd_n_dis] }
        compute := fun _ r n =>
          statRxdOf (r.signal .stat_rxd_vld n) (r.signal .stat_rxd_port n) (r.signal .stat_rxd_n_runt n)
            (r.signal .stat_rxd_n_dis n) }
  | .errTxw =>
      { domain := .operational
        reads := { signals := [.err_txw_vld, .err_txw_port, .err_txw_code] }
        compute := fun _ r n =>
          errTxOf (r.signal .err_txw_vld n) (r.signal .err_txw_port n) (r.signal .err_txw_code n) }
  | .errTxr =>
      { domain := .operational
        reads := { signals := [.err_txr_vld, .err_txr_port, .err_txr_code] }
        compute := fun _ r j n =>
          errTxOf ((r.signal .err_txr_vld n).getLsbD j.val) (lane (r.signal .err_txr_port n) j.val)
            (lane (r.signal .err_txr_code n) j.val) }
  | .errRx =>
      { domain := .operational
        reads := { signals := [.err_rx_vld, .err_rx_port, .err_rx_code] }
        compute := fun _ r j n =>
          errRxOf ((r.signal .err_rx_vld n).getLsbD j.val) (lane (r.signal .err_rx_port n) j.val)
            (lane (r.signal .err_rx_code n) j.val) }
  | .errCore =>
      { domain := .operational
        reads := { signals := [.err_core_vld, .err_core_port, .err_core_code] }
        compute := fun _ r n =>
          errRxOf (r.signal .err_core_vld n) (r.signal .err_core_port n) (r.signal .err_core_code n) }

/-! ## Clauses -/

namespace Global

inductive Clause where
  /-- The build is legal (spec <build-parameters>, <conv-build>). -/
  | paramsWellFormed
  /-- A3 (spec <a3>, <sig-rst-txc-n-rst-core-n>): the global resets rst_txc_n
  and rst_core_n are asserted together, as one power-on reset, and with one
  clock in Pilot B they deassert in the same cycle: on every cycle they are
  equal. An environment assumption, judged on every cycle (the operational
  domain starts when both are deasserted). -/
  | resetsTogether
  deriving Repr

def Clause.definition :
    Clause → Vera.Design.ClauseDefinition Params Signals Wires Events State
  | .paramsWellFormed => ⟨{}, fun p _ => ParamsWellFormed p⟩
  | .resetsTogether =>
      ⟨{ signals := [.rst_txc_n, .rst_core_n] }, fun _ r => ∀ n,
        r.signal .rst_txc_n n = r.signal .rst_core_n n⟩

def Clause.kind : Clause → Vera.Design.ClauseKind
  | .paramsWellFormed | .resetsTogether => .assumption

end Global

namespace Operational

inductive Clause where
  -- ### Assumptions
  /-- A1 (spec <a1>): legal client TX beats. -/
  | clientBeatsLegal
  /-- A2 (spec <a2>, <req-pck-007>): every client beat's words fit in its port's
  region less its one segment (SEG_W words) of headroom, beside the occupancy. -/
  | clientBeatsFitRegion
  /-- A4 (spec <a4>): PCS TX requests name a port id in 0..MAX_PORTS-1, at most
  k per MAX_PORTS cycles for a k × 200G port. -/
  | ptxRequestsLegal
  /-- A4, IF-PTX (spec <a4>, <sig-ptx-req-port>, <conv-port-map>): ptx_req_port
  names the TX calendar slot's port every cycle, ptx_req_vld or not: a port of
  the port map or an id outside the map, never an id inside a map port's range;
  a slot naming an id outside the map (unowned) carries no request; each port
  of the map owns its slots whatever its enables. Slot positions and the period
  are not checked (impact_rev615.md Q18). -/
  | ptxReqPortLegal
  /-- A5 (spec <a5>): prx_port is in 0..MAX_PORTS-1 on every cycle, and a
  k × 200G port has at most k valid cycles per MAX_PORTS cycles. -/
  | prxCyclesLegal
  /-- A5, IF-PRX (spec <a5>, <sig-prx-port>, <conv-port-map>): prx_port names a
  port of the port map or an id outside the map, and a slot naming an id
  outside the map (unowned) is invalid; each port of the map owns its RX slots
  whatever its enables (frames on an RX-disabled map port are dropped and
  counted in STAT-RXD n_dis). -/
  | prxSlotPortLegal
  /-- A5 (spec <a5>, <d11>): from the cycle holding a frame's /S/ through the
  cycle holding its /T/, every owned slot of the port is a valid cycle. -/
  | prxNoGapInFrame
  /-- A5 rate (spec <a5>, <req-top-017>, <scenario-cards-and-stimulus-i16>):
  per port, over any n consecutive owned slots, the frames that start and end
  within them total at most (n + G) × 8 × OUT_N bytes, each counted as
  8 + L + 12 bytes, G being that of REQ-TOP-017 (1, 2, 4, 2 at 200G, 400G,
  800G, 1.6T). Checked at each frame's end (`a5Next`), over the windows from a
  frame's /S/ slot to the end slot of the last frame: the port's slots count
  valid or not; L = |V| (D13), whatever ends the frame (D12); runts and frames
  on a disabled port count; only slots since the port's last RX enable,
  cfg_port_rst or speed change count. Single gaps are free: RX gaps need not
  follow DIC. -/
  | prxFramesWithinRate
  /-- A7 (spec <a7>): a read returns the last word written, unless ram_uerr
  flags it. -/
  | ramReturnsWritten
  /-- A8 (spec <a8>, <configuration-p1>): configuration changes only while the
  port is disabled in the direction the field affects, and in both directions
  for cfg_port_speed and cfg_max_pkt_bytes. -/
  | configQuasiStatic
  /-- A8 (spec <a8>, <configuration-p2>, <conv-port-map>): the port map
  (`pcs_map_member`) is legal and holds every enabled port, and the enabled
  ports' fields are in range. -/
  | portMapLegal
  /-- A8 (spec <a8>): cfg_port_en_tx is cleared only once the port's TX traffic
  has stopped and drained (no beat for the port, region empty, last frame
  ended on IF-PTX), and is never cleared or set while a frame of the port is in
  progress on IF-PTX. A port in cfg_port_rst is exempt. -/
  | txEnableChangesWhenDrained
  /-- A8 (spec <a8>): cfg_port_en_rx is cleared only once no frame of the port
  is in progress on IF-PRX and its last packet has left IF-RXC, and is never
  set while a frame of the port is in progress on IF-PRX. A port in
  cfg_port_rst is exempt. -/
  | rxEnableChangesWhenDrained
  -- ### TX guarantees
  /-- D10, REQ-PTX-001, REQ-TOP-015 (spec <d10>, <req-ptx-001>, <req-top-015>,
  <sig-ptx-vld>, <sig-ptx-port>): each request is answered PCS_RTN_DLY cycles
  later, and ptx_port is ptx_req_port of PCS_RTN_DLY cycles earlier on every
  cycle, ptx_vld or not, except the first PCS_RTN_DLY cycles after the global
  reset (the stretch's first cycles). -/
  | ptxAnswersRequests
  /-- REQ-RAM-001, 002 (spec <req-ram-001>, <req-ram-002>): IF-RAM writes are
  each port's packets as D3 parses its beats, the beats in beat order, each
  beat's words in one cycle at any delay before they are read (the exact
  1-cycle write of REQ-PCK-005 is a tx_pack requirement, Step 1;
  impact_rev615.md Q9); a runt or a sequence error under 64 bytes is never
  written (REQ-RAM-002 holds packet bytes of packets that can be sent, as
  REQ-PCK-004 and REQ-PCK-011 restate). -/
  | ramWritesMatchBeats
  /-- REQ-PCK-007, E4 (spec <req-pck-007>): no beat that fits is dropped, and the
  overflow beat is the first beat whose words do not fit the region's free
  words less SEG_W, by the occupancy at the cycle its words are written (words
  written less words read or skipped, at the IF-RAM pins): it is not written
  whole, but in the overflow form (its first segment into the headroom when a
  packet is open). Judged on every trace: under A2 no beat overflows, so a
  dropped beat fails it; an overflow beat exists only on the traces that break
  A2 on purpose (card 12, card 22), as before. The tx_pack check that counts is
  S1-OB-22 (Step 1; impact_rev615.md Q8). -/
  | txOverflowOnlyBeyondA2
  /-- REQ-RAM-001, 003, 004 (spec <req-ram-001>, <req-ram-003>, <req-ram-004>):
  IF-RAM reads are in order, of written words. -/
  | ramReadsInOrder
  /-- TXRD (spec <txrd-rd-vld-rd-port-rd-nw>, <errtx-uerr>): the IF-RAM reads of a
  cycle all lie in one TX-enabled port's region, as mac_core issues at most one
  read command a cycle; so the words returned in a cycle (and its one ERR-TX
  UERR event) belong to one port. -/
  | ramReadsOnePort
  /-- D5, REQ-TOP-002 (spec <d5>, <req-top-002>): IF-PTX columns are idle,
  start, frame or end columns. -/
  | ptxColumnsEncoded
  /-- D6, REQ-TOP-003 (spec <d6>, <req-top-003>): each gap is g_k plus whole idle
  columns. -/
  | ptxGapsFollowDic
  /-- D7, REQ-TOP-005 (spec <d7>, <req-top-005>): a frame starts only when its
  packet is sendable. -/
  | ptxFramesStartSendable
  /-- D4, D8, D9, REQ-TOP-001, 006 (spec <d4>, <d8>, <d9>, <req-top-001>,
  <req-top-006>): per port p, in order, each frame on IF-PTX for p is p's next
  packet as the client sent it on txc_data for p (D1 to D3), whole, cut or with
  UERR. A frame on p that is another port's packet, or that p has no packet
  for (p disabled), fails. -/
  | ptxFramesMatchPackets
  /-- REQ-PTX-003 (spec <req-ptx-003>): frames are 64 to cfg_max_pkt_bytes
  bytes, except a packet with status BAD closed by D3 rule 4 or 5, which can
  reach cfg_max_pkt_bytes + 8 × SEG_W (sent with ~FCS). -/
  | ptxFrameLengthLegal
  /-- D8, REQ-TOP-005 (spec <d8>, <req-top-005>): a cut frame is a legal
  underrun of a packet the client fell behind after its frame could start. -/
  | ptxUnderrunLegal
  /-- REQ-TOP-001, 007 (spec <req-top-001>, <req-top-007>): per port p, every
  packet the client sent for p appears as a frame on IF-PTX for p, and every
  frame ends. With `ptxFramesMatchPackets`, p's frames are exactly p's packets,
  in order. -/
  | txFramesComplete
  /-- Statistics (spec <statistics>, <stat-tx-statistics-events-from-tx-pack-t>):
  STAT-TX events name a port and a defined kind. -/
  | statTxEventsLegal
  /-- Statistics (spec <statistics>, <stat-tx-statistics-events-from-tx-pack-t>):
  per port and side, in packet order, each STAT-TX event is the model's next,
  field by field: write side beat by beat (kind; len, mc, bc where the event
  has a packet; the events of one beat in any order), read side packet by
  packet (kind, len, mc, bc). A CORRUPT or BAD packet raises no read-side
  event, cut or not. -/
  | statTxEventsMatch
  /-- Statistics (spec <statistics>): at the end, per port, no STAT-TX event
  missing or extra on either side. -/
  | statTxEventsComplete
  /-- ERR-TX (spec <err-tx-and-err-rx-error-events-to-csr-mo>): events name a port
  in range, with codes of their side and at most the events per cycle the spec
  allows. -/
  | errTxEventsLegal
  /-- Error events (spec <check-error-events>, <errtx-uerr>): per port, each
  ERR-TX write-side event is the next beat's codes (D1, D3; REQ-PCK-007 on a
  port that broke A2), in beat order; each UERR event is the port's next owed
  one, never ahead of it: one per cycle, for the first word in word order
  among the words returned in the cycle with ram_uerr, carrying that word's
  row and bank; no TXRD_ORDER. -/
  | errTxEventsMatch
  /-- Error events (spec <check-error-events>, <errtx-underrun>, <errtx-uerr>):
  at the end, per port, no ERR-TX event missing or extra: write side, one UERR
  per cycle with a ram_uerr word, exactly one UNDERRUN per cut frame (D8). -/
  | errTxEventsComplete
  -- ### RX guarantees
  /-- D16, REQ-TOP-010 (spec <d16>, <req-top-010>): IF-RXC beats follow the
  client beat rules (valid segments contiguous from the first wire segment,
  only an EOP segment partial, at most 2 SOP and 2 EOP, no SOP inside a packet
  and no segment outside one, rxc_eop_err the OR of the causes), and a packet
  still open at the end of a beat has at least 64 bytes delivered, whatever
  SEG_W (REQ-TOP-010 states it; it is no handout rule). -/
  | rxcBeatsWellFormed
  /-- D16, REQ-TOP-015 (spec <d16>, <req-top-015>): rxc_vld = 1 only on a beat
  with a valid segment; a beat with none is driven with rxc_vld = 0. -/
  | rxcVldOnlySegments
  /-- D16, REQ-TOP-015 (spec <d16>, <req-top-015>, <sig-rxc-port>): rxc_port is
  prx_port delayed by the MAC's RX pipeline, one constant delay D on every
  cycle, rxc_vld or not; D is the design's and is not stated, so the clause
  keeps the delays in 0..15 that still explain rxc_port (and the beats,
  `rxcBeatsFollowCalendar`, `rxcSegmentsInTime`), and fails on the cycle the
  last one dies by rxc_port. REQ-TOP-015: rxc_port is don't-care only in "the
  first cycles of the RX pipeline delay (rxc_port, D16) after the global
  reset", the first D cycles of the stretch; cfg_port_rst exempts nothing. -/
  | rxcPortFollowsPrx
  /-- D16 (spec <d16>): with the RX pipeline delay D, port p's k-th IF-RXC beat
  (cycle, rxc_vld or not) is p's beat for its k-th IF-PRX cycle, D cycles
  before; a beat carries no byte that arrived in a later IF-PRX cycle of the
  port than its own (the port map is not read, spec <conv-port-map>: a beat on
  a slot outside the map breaks this bound already). Fails on the cycle the
  last delay explaining rxc_port dies by this. D16 is bounds only: which bytes
  a beat carries is the design's choice within REQ-TOP-010 and REQ-TOP-018; the
  segment handout rule is rx_unpack's (REQ-UPK-009, Step 1). -/
  | rxcBeatsFollowCalendar
  /-- REQ-TOP-018, RX delivery (spec <req-top-018>): with the RX pipeline delay
  D, every segment of port p is on IF-RXC by p's beat for the second of p's
  slots after the IF-PRX cycle holding the segment's last byte. Fails on the
  cycle the last delay explaining rxc_port and the beats dies by this. -/
  | rxcSegmentsInTime
  /-- D15, D16, REQ-TOP-008 (spec <d15>, <d16>, <req-top-008>): per port p, in
  order, each packet on IF-RXC for p is p's next delivered frame of IF-PRX
  (D_p), bytes and causes. A packet on p that is another port's frame, or that
  p has no frame for (p disabled), fails. -/
  | rxPacketsMatchFrames
  /-- REQ-TOP-008 (spec <req-top-008>): per port p, every frame of D_p appears as
  a packet on IF-RXC for p. With `rxPacketsMatchFrames`, p's packets are
  exactly D_p, in order. -/
  | rxPacketsComplete
  /-- REQ-TOP-009 (spec <req-top-009>, <cause-int-drop>): INT_DROP never. -/
  | rxNoIntDrop
  /-- Statistics (spec <statistics>, <stat-rx-statistics-events-from-rx-unpack>,
  <stat-rxd-counts-of-frames-with-no-rxdesc>): STAT-RX and STAT-RXD events name a
  port, with legal counts. -/
  | statRxEventsLegal
  /-- Statistics (spec <statistics>, <stat-rx-statistics-events-from-rx-unpack>,
  <stat-rxd-counts-of-frames-with-no-rxdesc>): per port, each STAT-RX event is
  the model's next, in packet order, field by field (drop, len, mc, bc, ctl,
  cause, and oor with LEN); each STAT-RXD record is the model's next in IF-PRX
  cycle order over all ports (port, n_runt, n_dis, n_lost), with no order
  relative to STAT-RX (impact_rev615.md Q14). -/
  | statRxEventsMatch
  /-- Statistics (spec <statistics>): at the end, no STAT-RX event or STAT-RXD
  record missing or extra. -/
  | statRxEventsComplete
  /-- ERR-RX (spec <err-tx-and-err-rx-error-events-to-csr-mo>): events name a port
  in range, with codes of their source (rx_unpack or mac_core). -/
  | errRxEventsLegal
  /-- Error events (spec <check-error-events>, <errrx-too-long-err-char-seq-err-fcs-len>,
  <errrx-rx-runt>): per port, each ERR-RX event is the next one D13 and D14
  give on its lane, in packet order: rx_unpack's with each packet's cause bits,
  or RX_RUNT only for a runt; mac_core's with RX_RUNT for a runt with no RXDESC
  entry. -/
  | errRxEventsMatch
  /-- Error events (spec <check-error-events>): at the end, per port, no ERR-RX
  event missing or extra. -/
  | errRxEventsComplete
  deriving Repr

def Clause.definition :
    Clause → Vera.Design.ClauseDefinition Params Signals Wires Events State
  | .clientBeatsLegal =>
      ⟨{ wires := [.txIn] }, fun p r => ∀ n, ((r.wire .txIn n).beat.all (·.a1Ok p)) = true⟩
  | .clientBeatsFitRegion =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n, (r.wire .txStep n).checks.a2Ok = true⟩
  | .ptxRequestsLegal =>
      ⟨{ signals := [.ptx_req_vld, .ptx_req_port], wires := [.cfg] }, fun p r => ∀ n,
        calendarRateOk p (r.wire .cfg) (r.signal .ptx_req_vld) (r.signal .ptx_req_port) n = true⟩
  | .prxCyclesLegal =>
      ⟨{ signals := [.prx_vld, .prx_port], wires := [.cfg] }, fun p r => ∀ n,
        ((r.signal .prx_port n).toNat < p.MAX_PORTS &&
          calendarRateOk p (r.wire .cfg) (r.signal .prx_vld) (r.signal .prx_port) n) = true⟩
  | .ptxReqPortLegal =>
      ⟨{ signals := [.ptx_req_vld, .ptx_req_port], wires := [.cfg] }, fun p r => ∀ n,
        slotPortOk p (r.wire .cfg n) (r.signal .ptx_req_vld n) (r.signal .ptx_req_port n).toNat = true⟩
  | .prxSlotPortLegal =>
      ⟨{ signals := [.prx_vld, .prx_port], wires := [.cfg] }, fun p r => ∀ n,
        slotPortOk p (r.wire .cfg n) (r.signal .prx_vld n) (r.signal .prx_port n).toNat = true⟩
  | .prxNoGapInFrame =>
      ⟨{ wires := [.rxStep] }, fun _ r => ∀ n, (r.wire .rxStep n).checks.prxGapOk = true⟩
  | .prxFramesWithinRate =>
      ⟨{ wires := [.rxStep] }, fun _ r => ∀ n, (r.wire .rxStep n).checks.rateOk = true⟩
  | .ramReturnsWritten =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n, (r.wire .txStep n).checks.ramAsWritten = true⟩
  | .configQuasiStatic =>
      ⟨{ wires := [.cfg] }, fun p r => ∀ n, configStaticOk p (r.wire .cfg) n = true⟩
  | .portMapLegal =>
      ⟨{ wires := [.cfg] }, fun p r => ∀ n, portMapOk p (r.wire .cfg n) = true⟩
  | .txEnableChangesWhenDrained =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n, (r.wire .txStep n).checks.enableOk = true⟩
  | .rxEnableChangesWhenDrained =>
      ⟨{ wires := [.rxStep] }, fun _ r => ∀ n, (r.wire .rxStep n).checks.enableOk = true⟩
  | .ptxAnswersRequests =>
      ⟨{ signals := [.ptx_req_vld, .ptx_req_port, .ptx_vld, .ptx_port], wires := [.cfg] },
        fun p r => ∀ n, ptxAnswersOk p (r.wire .cfg) (r.signal .ptx_req_vld)
          (r.signal .ptx_req_port) (r.signal .ptx_vld) (r.signal .ptx_port) n = true⟩
  | .ramWritesMatchBeats =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n, (r.wire .txStep n).checks.writeOk = true⟩
  | .txOverflowOnlyBeyondA2 =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n, (r.wire .txStep n).checks.overflowOk = true⟩
  | .ramReadsInOrder =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n, (r.wire .txStep n).checks.readOk = true⟩
  | .ramReadsOnePort =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n, (r.wire .txStep n).checks.readOnePort = true⟩
  | .ptxColumnsEncoded =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n, (r.wire .txStep n).checks.encodingOk = true⟩
  | .ptxGapsFollowDic =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n, (r.wire .txStep n).checks.gapOk = true⟩
  | .ptxFramesStartSendable =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n, (r.wire .txStep n).checks.startOk = true⟩
  | .ptxFramesMatchPackets =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n,
        (r.wire .txStep n).checks.frames.all (fun f => f.expected == some f.observed) = true⟩
  | .ptxFrameLengthLegal =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n,
        (r.wire .txStep n).checks.frames.all (·.lenOk) = true⟩
  | .ptxUnderrunLegal =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n,
        ((r.wire .txStep n).checks.frames.all (·.underrunOk) &&
          (r.wire .txStep n).checks.behindOk) = true⟩
  | .txFramesComplete =>
      ⟨{ states := [.tx] }, fun _ r =>
        (r.state .tx).final.ports.all (fun pt => pt.pkts.all (·.frameDone) && !pt.dec.inFrame) =
          true⟩
  | .statTxEventsLegal =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n, (r.wire .txStep n).checks.statOk = true⟩
  | .statTxEventsMatch =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n, (r.wire .txStep n).checks.statMatch = true⟩
  | .statTxEventsComplete =>
      ⟨{ states := [.tx] }, fun _ r => (r.state .tx).final.ports.all (·.statsDone) = true⟩
  | .errTxEventsLegal =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n, (r.wire .txStep n).checks.errOk = true⟩
  | .errTxEventsMatch =>
      ⟨{ wires := [.txStep] }, fun _ r => ∀ n, (r.wire .txStep n).checks.errMatch = true⟩
  | .errTxEventsComplete =>
      ⟨{ states := [.tx] }, fun _ r => (r.state .tx).final.ports.all (·.errsDone) = true⟩
  | .rxcBeatsWellFormed =>
      ⟨{ wires := [.rxStep] }, fun _ r => ∀ n, (r.wire .rxStep n).checks.beatsOk = true⟩
  | .rxcVldOnlySegments =>
      ⟨{ signals := [.rxc_vld, .rxc_seg_vld] }, fun p r => ∀ n,
        rxcVldOk p (r.signal .rxc_vld n) (r.signal .rxc_seg_vld n) = true⟩
  | .rxcPortFollowsPrx =>
      ⟨{ wires := [.rxStep] }, fun _ r => ∀ n, (r.wire .rxStep n).checks.portOk = true⟩
  | .rxcBeatsFollowCalendar =>
      ⟨{ wires := [.rxStep] }, fun _ r => ∀ n, (r.wire .rxStep n).checks.calendarOk = true⟩
  | .rxcSegmentsInTime =>
      ⟨{ wires := [.rxStep] }, fun _ r => ∀ n, (r.wire .rxStep n).checks.deliveryOk = true⟩
  | .rxPacketsMatchFrames =>
      ⟨{ wires := [.rxStep] }, fun _ r => ∀ n,
        (r.wire .rxStep n).checks.pkts.all (fun k => k.expected == some k.observed) = true⟩
  | .rxPacketsComplete =>
      ⟨{ states := [.rx] }, fun _ r =>
        (r.state .rx).final.ports.all (fun pt => pt.expect.isEmpty && pt.rxc.isNone) = true⟩
  | .rxNoIntDrop =>
      ⟨{ signals := [.rxc_vld, .rxc_seg_vld, .rxc_eop, .rxc_err_cause, .stat_rx_vld,
          .stat_rx_cause, .stat_rxd_vld, .stat_rxd_n_lost] },
        fun p r => ∀ n, noIntDropOk p (r.signal .rxc_vld) (r.signal .rxc_seg_vld)
          (r.signal .rxc_eop) (r.signal .rxc_err_cause) (r.signal .stat_rx_vld)
          (r.signal .stat_rx_cause) (r.signal .stat_rxd_vld) (r.signal .stat_rxd_n_lost) n = true⟩
  | .statRxEventsLegal =>
      ⟨{ wires := [.rxStep] }, fun _ r => ∀ n, (r.wire .rxStep n).checks.statOk = true⟩
  | .statRxEventsMatch =>
      ⟨{ wires := [.rxStep] }, fun _ r => ∀ n, (r.wire .rxStep n).checks.statMatch = true⟩
  | .statRxEventsComplete =>
      ⟨{ states := [.rx] }, fun _ r => (r.state .rx).final.statsDone = true⟩
  | .errRxEventsLegal =>
      ⟨{ wires := [.rxStep] }, fun _ r => ∀ n, (r.wire .rxStep n).checks.errOk = true⟩
  | .errRxEventsMatch =>
      ⟨{ wires := [.rxStep] }, fun _ r => ∀ n, (r.wire .rxStep n).checks.errMatch = true⟩
  | .errRxEventsComplete =>
      ⟨{ states := [.rx] }, fun _ r => (r.state .rx).final.ports.all (·.errsDone) = true⟩

def Clause.kind : Clause → Vera.Design.ClauseKind
  | .clientBeatsLegal | .clientBeatsFitRegion | .ptxRequestsLegal | .ptxReqPortLegal
  | .prxCyclesLegal | .prxSlotPortLegal | .prxNoGapInFrame | .prxFramesWithinRate
  | .ramReturnsWritten
  | .configQuasiStatic | .portMapLegal | .txEnableChangesWhenDrained
  | .rxEnableChangesWhenDrained => .assumption
  | _ => .guarantee

/-- Judged at the end of the observation: the test drains the MAC first. -/
def Clause.atTraceEnd : Clause → Bool
  | .txFramesComplete | .statTxEventsComplete | .rxPacketsComplete | .statRxEventsComplete
  | .errTxEventsComplete | .errRxEventsComplete => true
  | _ => false

end Operational

def designSpec : Vera.Design.Spec Params Domain Signals Wires Events State where
  activation
    | .global => .always
    | .operational => .wire .operationalActive
    | .reset => .wire .resetActive
  wire := Wires.Field.definition
  event := Events.Field.definition
  state := State.Field.definition
  clauses
    | .global =>
      { Clause := Global.Clause
        clause := Global.Clause.definition
        kind := Global.Clause.kind }
    | .operational =>
      { Clause := Operational.Clause
        clause := Operational.Clause.definition
        atTraceEnd := Operational.Clause.atTraceEnd
        kind := Operational.Clause.kind }
    | .reset => .empty

#veraDesignCheck designSpec

def Spec {N : Nat} (p : Params) (signals : Signals N p) : Prop :=
  designSpec.Denotes signals

end mac_top_pack_unpack_pilot.spec.formal
