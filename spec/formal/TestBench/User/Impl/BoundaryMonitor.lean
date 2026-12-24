import mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Impl.BoundaryMonitor

/-!
# Boundary monitor

Runs in the operational domain. Decodes the configuration (`cfg`), marks the
transaction-start events (`txSop`, `ptxStart`, `prxStart`, `rxcSop`) and the
coverage events of the configuration, the RX calendar, txc_bp and the STAT and
ERR pins (`cfgMap`, `calendar`, `cfgChange`, `bpChange`, `statTxw`, `statTxr`,
`statRxd`, `errTxw`, `errTxr`, `errRx`, `errCore`), and
judges the clauses that read only signals and configuration:

| Cause            | Clause                | Reads                                      |
|------------------|-----------------------|--------------------------------------------|
| `ptxRequest`     | `ptxRequestsLegal`    | this cycle and the MAX_PORTS-1 before      |
| `ptxReqPort`     | `ptxReqPortLegal`     | this cycle                                 |
| `prxCycle`       | `prxCyclesLegal`      | this cycle and the MAX_PORTS-1 before      |
| `prxSlot`        | `prxSlotPortLegal`    | this cycle                                 |
| `configChange`   | `configQuasiStatic`   | this cycle's and the previous cycle's cfg  |
| `portMap`        | `portMapLegal`        | this cycle                                 |
| `ptxAnswer`      | `ptxAnswersRequests`  | the request PCS_RTN_DLY cycles before      |
| `rxIntDrop`      | `rxNoIntDrop`         | this cycle                                 |
| `rxcEmptyBeat`   | `rxcVldOnlySegments`  | this cycle                                 |

"Before" counts only cycles of the same operational stretch: the runtime
restarts the monitor from `init` at each stretch, as the spec slices its
traces per stretch. The state keeps the previous configuration and the last
`histLen p` IF-PTX request and IF-PRX (valid, port) samples, most recent
first. Every clause is judged per cycle; none is judged at the end.
-/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.BoundaryMonitor

open Generated.Impl.BoundaryMonitor

variable {p : Params}

/-- A calendar sample: valid and port id. -/
abbrev Sample := Bool × BitVec portW

/-- Past samples kept: enough for a MAX_PORTS window and for the request
PCS_RTN_DLY cycles back. -/
def histLen (p : Params) : Nat := max p.MAX_PORTS p.PCS_RTN_DLY

structure State (p : Params) where
  /-- The configuration of the previous cycle of the stretch. -/
  prevCfg : Option (List PortCfg) := none
  /-- ptx_req_vld and ptx_req_port of the previous cycles, most recent first,
  at most `histLen` of them. -/
  reqHist : List Sample := []
  /-- prx_vld and prx_port of the previous cycles, as `reqHist`. -/
  prxHist : List Sample := []
  /-- Cycles of the stretch so far (messages, and the `calendar` event). -/
  cycle : Nat := 0
  /-- txc_bp of the previous cycle of the stretch (the `bpChange` event). -/
  prevBp : Option (BitVec p.MAX_PORTS) := none

def idle (p : Params) : Produced p :=
  { cfg := default
    txSop := none
    ptxStart := none
    prxStart := none
    rxcSop := none
    cfgMap := none
    calendar := none
    cfgChange := fun _ => none
    bpChange := fun _ => none
    statTxw := fun _ => none
    statTxr := fun _ => none
    statRxd := none
    errTxw := none
    errTxr := fun _ => none
    errRx := fun _ => none
    errCore := none }

def init (p : Params) : State p :=
  {}

/-! ## Wires and events (as `Wires.Field.definition` and
`Events.Field.definition`, on one cycle) -/

/-- The `cfg` wire. -/
def cfgOf (p : Params) (x : CycleInput p) : List PortCfg :=
  (List.finRange p.MAX_PORTS).map fun q =>
    let vld := x.cfg_mc_list_vld q
    let addr := x.cfg_mc_list_addr q
    { enTx := x.cfg_port_en_tx q
      enRx := x.cfg_port_en_rx q
      rst := x.cfg_port_rst q
      speed := (x.cfg_port_speed q).toNat
      base := (x.cfg_tx_df_base q).toNat
      size := (x.cfg_tx_df_size q).toNat
      thres := (x.cfg_stream_thres q).toNat
      xoff := (x.cfg_bp_xoff_thres q).toNat
      xon := (x.cfg_bp_xon_thres q).toNat
      maxLen := (x.cfg_max_pkt_bytes q).toNat
      macSa := x.cfg_mac_sa q
      promisc := x.cfg_promisc q
      mcRxEn := x.cfg_mc_rx_en q
      mcList := (List.range p.MC_LIST_N).filterMap fun i =>
        if vld.getLsbD i then some (lane addr i) else none
      addrCheckEn := x.cfg_addr_check_en q
      dropBadSfd := x.cfg_drop_bad_sfd q
      dropCtl := x.cfg_drop_ctl q
      inMap := x.pcs_map_member q }

def txSopOf (x : CycleInput p) : Option (BitVec portW) :=
  if x.txc_vld && (x.txc_sop &&& x.txc_seg_vld) != 0 then some x.txc_port else none

def ptxStartOf (p : Params) (x : CycleInput p) : Option (BitVec portW) :=
  if x.ptx_vld && (columnsOf p x.ptx_d x.ptx_c).any isStartColumn then some x.ptx_port
  else none

def prxStartOf (p : Params) (x : CycleInput p) : Option (BitVec portW) :=
  if x.prx_vld && (columnsOf p x.prx_d x.prx_c).any (·.head?.any (·.isCtl Code.start)) then
    some x.prx_port
  else none

def rxcSopOf (x : CycleInput p) : Option (BitVec portW) :=
  if x.rxc_vld && (x.rxc_sop &&& x.rxc_seg_vld) != 0 then some x.rxc_port else none

/-! ## Clause predicates on one cycle

Each is the spec's predicate at cycle n, with the trace values before n read
from the kept history: `hist[j-1]` is cycle n - j, and exists iff j <= n
(for j up to `histLen`). -/

/-- The sample j cycles back: j = 0 is this cycle. -/
def sampleBack (cur : Sample) (hist : List Sample) (j : Nat) : Option Sample :=
  if j = 0 then some cur else hist[j - 1]?

/-- The `calendar` event: prx_port j cycles back from the kept history. -/
def calendarNow (p : Params) (st : State p) (x : CycleInput p) (cfg : List PortCfg) :
    Option CalendarCov :=
  calendarOf p cfg st.cycle fun j => (sampleBack (x.prx_vld, x.prx_port) st.prxHist j).map (·.2)

/-- `windowCount`: the cycles of the last MAX_PORTS, this one included, valid
for the port this cycle names. -/
def windowCountNow (p : Params) (cur : Sample) (hist : List Sample) : Nat :=
  (List.range p.MAX_PORTS).countP fun j =>
    match sampleBack cur hist j with
    | some (v, q) => v && q == cur.2
    | none => false

/-- `calendarRateOk` at this cycle. -/
def calendarRateNow (p : Params) (cfg : List PortCfg) (cur : Sample) (hist : List Sample) :
    Bool :=
  !cur.1 || (cur.2.toNat < p.MAX_PORTS &&
    windowCountNow p cur hist ≤ 2 ^ (cfgAt cfg cur.2.toNat).speed)

/-- `ptxAnswersOk` at this cycle: the request PCS_RTN_DLY cycles back, if the
stretch has that many cycles. -/
def ptxAnswersNow (p : Params) (cfg : List PortCfg) (req : Sample) (hist : List Sample)
    (vld : Bool) (port : BitVec portW) : Bool :=
  match sampleBack req hist p.PCS_RTN_DLY with
  | none => true
  | some (rv, q) =>
    port == q &&
      (if !rv then !vld
       else p.MAX_PORTS ≤ q.toNat || (cfgAt cfg q.toNat).rst || vld)

/-- `configStaticOk` at this cycle. -/
def configStaticNow (p : Params) (prev : Option (List PortCfg)) (cfg : List PortCfg) : Bool :=
  prev.all fun pr => (List.range p.MAX_PORTS).all fun q => (cfgAt pr q).changeOk (cfgAt cfg q)

/-- `noIntDropOk` at this cycle. -/
def noIntDropNow (p : Params) (x : CycleInput p) : Bool :=
  (!x.rxc_vld || (List.range p.NUM_SEG).all fun s =>
      !(x.rxc_seg_vld.getLsbD s && x.rxc_eop.getLsbD s) ||
        !(lane x.rxc_err_cause s).getLsbD Cause.INT_DROP.bit) &&
    (List.range statRxLanes).all (fun i =>
      !x.stat_rx_vld.getLsbD i || !(lane x.stat_rx_cause i).getLsbD Cause.INT_DROP.bit) &&
    (!x.stat_rxd_vld || x.stat_rxd_n_lost == 0)

/-- The causes this monitor decides, all per cycle. -/
def stepCauses : List ErrorCause :=
  [.ptxRequest, .ptxReqPort, .prxCycle, .prxSlot, .configChange, .portMap, .ptxAnswer,
   .rxIntDrop, .rxcEmptyBeat]

/-- Each owned cause's clause at this cycle; true for causes it does not own. -/
def stepOk (p : Params) (st : State p) (x : CycleInput p) (cfg : List PortCfg) :
    ErrorCause → Bool
  | .ptxRequest => calendarRateNow p cfg (x.ptx_req_vld, x.ptx_req_port) st.reqHist
  | .ptxReqPort => slotPortOk p cfg x.ptx_req_vld x.ptx_req_port.toNat
  | .prxCycle =>
      x.prx_port.toNat < p.MAX_PORTS && calendarRateNow p cfg (x.prx_vld, x.prx_port) st.prxHist
  | .prxSlot => slotPortOk p cfg x.prx_vld x.prx_port.toNat
  | .configChange => configStaticNow p st.prevCfg cfg
  | .portMap => portMapOk p cfg
  | .ptxAnswer => ptxAnswersNow p cfg (x.ptx_req_vld, x.ptx_req_port) st.reqHist x.ptx_vld x.ptx_port
  | .rxIntDrop => noIntDropNow p x
  | .rxcEmptyBeat => rxcVldOk p x.rxc_vld x.rxc_seg_vld
  | _ => true

def stepErrors (p : Params) (st : State p) (x : CycleInput p) (cfg : List PortCfg) :
    List ErrorCause :=
  stepCauses.filter fun c => !stepOk p st x cfg c

/-! ## Messages -/

/-- A cause's name. -/
def causeName (c : ErrorCause) : String := ((reprStr c).splitOn ".").getLast!

def boolTxt (b : Bool) : String := if b then "1" else "0"

def speedTxt (s : Nat) : String := s!"{2 ^ s} x 200G"

def calendarDetail (p : Params) (cfg : List PortCfg) (what : String) (cur : Sample)
    (hist : List Sample) : String :=
  let q := cur.2.toNat
  if p.MAX_PORTS ≤ q then s!"{what} names port id {q}, out of 0..{p.MAX_PORTS - 1}"
  else
    let k := 2 ^ (cfgAt cfg q).speed
    s!"{what} for port {q}: {windowCountNow p cur hist} valid cycles in the last {p.MAX_PORTS}, " ++
      s!"over the {k} a {speedTxt (cfgAt cfg q).speed} port may use"

def changedFields (a b : PortCfg) : List String :=
  let f := fun (name : String) (x y : String) => if x == y then none else some s!"{name} {x} -> {y}"
  [f "cfg_tx_df_base" (toString a.base) (toString b.base),
   f "cfg_tx_df_size" (toString a.size) (toString b.size),
   f "cfg_stream_thres" (toString a.thres) (toString b.thres),
   f "cfg_bp_xoff_thres" (toString a.xoff) (toString b.xoff),
   f "cfg_bp_xon_thres" (toString a.xon) (toString b.xon),
   f "cfg_mac_sa" (toString a.macSa.toNat) (toString b.macSa.toNat),
   f "cfg_promisc" (boolTxt a.promisc) (boolTxt b.promisc),
   f "cfg_mc_rx_en" (boolTxt a.mcRxEn) (boolTxt b.mcRxEn),
   f "cfg_mc_list" (toString (a.mcList.map (·.toNat))) (toString (b.mcList.map (·.toNat))),
   f "cfg_addr_check_en" (boolTxt a.addrCheckEn) (boolTxt b.addrCheckEn),
   f "cfg_drop_bad_sfd" (boolTxt a.dropBadSfd) (boolTxt b.dropBadSfd),
   f "cfg_drop_ctl" (boolTxt a.dropCtl) (boolTxt b.dropCtl),
   f "pcs_map_member" (boolTxt a.inMap) (boolTxt b.inMap),
   f "cfg_max_pkt_bytes" (toString a.maxLen) (toString b.maxLen),
   f "cfg_port_speed" (toString a.speed) (toString b.speed)].filterMap id

/-- The rules of `portMapOk` the configuration breaks, by port. -/
def portMapBroken (p : Params) (cfg : List PortCfg) : List String :=
  let c := cfgAt cfg
  let k := fun q => 2 ^ (c q).speed
  let ids := (List.range p.MAX_PORTS).filter fun q => (c q).enTx || (c q).enRx
  let mapIds := (List.range p.MAX_PORTS).filter fun q => (c q).inMap
  let txIds := ids.filter fun q => (c q).enTx
  let rxIds := ids.filter fun q => (c q).enRx
  let perPort := fun (qs : List Nat) (name : String) (ok : Nat → Bool) =>
    qs.filterMap fun q => if ok q then none else some s!"port {q}: {name}"
  perPort ids "enabled but not a port of the port map (pcs_map_member = 0)" (fun q => (c q).inMap) ++
  perPort mapIds "map port's id not aligned to its speed or past MAX_PORTS"
    (fun q => q % k q == 0 && q + k q ≤ p.MAX_PORTS) ++
  (if (mapIds.map k).sum ≤ p.MAX_PORTS then [] else
    [s!"the port map uses {(mapIds.map k).sum} calendar slots, over MAX_PORTS {p.MAX_PORTS}"]) ++
  perPort mapIds "id range overlaps another map port's"
    (fun q => mapIds.all fun q' => q == q' || q + k q ≤ q' || q' + k q' ≤ q) ++
  perPort ids "cfg_max_pkt_bytes out of 1518..MAX_PKT_BYTES"
    (fun q => 1518 ≤ (c q).maxLen && (c q).maxLen ≤ p.MAX_PKT_BYTES) ++
  perPort txIds "TX region empty or past TX_DF_DEPTH"
    (fun q => 1 ≤ (c q).size && (c q).base + (c q).size ≤ p.TX_DF_DEPTH) ++
  perPort txIds "cfg_stream_thres out of range"
    (fun q => (c q).thres * (8 * p.SEG_W) < p.MAX_PKT_BYTES + 8 * p.SEG_W &&
      (c q).thres * p.SEG_W ≤ (c q).xoff) ++
  perPort txIds "cfg_bp_xon_thres / cfg_bp_xoff_thres out of 1..region words - SEG_W, xon < xoff"
    (fun q => 1 ≤ (c q).xon && (c q).xon < (c q).xoff && (c q).xoff + p.SEG_W ≤ (c q).regionWords p) ++
  perPort txIds "A2 xoff rule: xoff - 1 + (R + D_BP) x IN_W over the region less SEG_W of headroom"
    (fun q => (c q).xoff - 1 + (p.R + p.D_BP) * p.IN_W + p.SEG_W ≤ (c q).regionWords p) ++
  perPort txIds s!"A2 xon rule: cfg_bp_xon_thres under xonMin"
    (fun q => xonMin p (k q) ≤ (c q).xon) ++
  perPort txIds "TX region overlaps another TX-enabled port's"
    (fun q => txIds.all fun q' =>
      q == q' || (c q).base + (c q).size ≤ (c q').base || (c q').base + (c q').size ≤ (c q).base) ++
  perPort rxIds "cfg_mac_sa is a group or zero address, or a multicast entry is not a group address"
    (fun q => !isGroupMac (c q).macSa && (c q).macSa != 0 && (c q).mcList.all isGroupMac)

def answerDetail (p : Params) (cfg : List PortCfg) (req : Sample) (hist : List Sample)
    (vld : Bool) (port : BitVec portW) : String :=
  let d := p.PCS_RTN_DLY
  match sampleBack req hist d with
  | none => ""
  | some (rv, q) =>
    if port != q then
      s!"ptx_port {port.toNat} (ptx_vld = {boolTxt vld}), but ptx_req_port {d} cycles before was " ++
        s!"{q.toNat}: ptx_port follows ptx_req_port every cycle (REQ-TOP-015)"
    else if !rv then s!"IF-PTX answer for port {port.toNat} with no request {d} cycles before"
    else s!"request for port {q.toNat} {d} cycles before not answered (ptx_vld = 0; port " ++
      s!"not in reset, cfg_port_rst = {boolTxt (cfgAt cfg q.toNat).rst})"

def message (p : Params) (st : State p) (x : CycleInput p) (cfg : List PortCfg)
    (c : ErrorCause) : String :=
  let detail : String := match c with
    | .ptxRequest => calendarDetail p cfg "PCS TX request" (x.ptx_req_vld, x.ptx_req_port) st.reqHist
    | .prxCycle =>
        if p.MAX_PORTS ≤ x.prx_port.toNat then
          s!"prx_port {x.prx_port.toNat} out of 0..{p.MAX_PORTS - 1}"
        else calendarDetail p cfg "IF-PRX valid cycle" (x.prx_vld, x.prx_port) st.prxHist
    | .ptxReqPort =>
        let q := x.ptx_req_port.toNat
        if idUsed p cfg q then s!"ptx_req_port {q} is inside a port-map port's id range (not a map port's own id)"
        else s!"PCS TX request (ptx_req_vld = 1) for id {q}, outside the port map (an unowned slot; pcs_map_member)"
    | .prxSlot =>
        let q := x.prx_port.toNat
        if idUsed p cfg q then s!"prx_port {q} is inside a port-map port's id range (not a map port's own id)"
        else s!"valid IF-PRX cycle (prx_vld = 1) for id {q}, outside the port map (an unowned slot; pcs_map_member)"
    | .configChange =>
        let prev := st.prevCfg.getD []
        let ports := (List.range p.MAX_PORTS).filter fun q => !(cfgAt prev q).changeOk (cfgAt cfg q)
        "; ".intercalate (ports.map fun q =>
          s!"port {q} (en_tx {boolTxt (cfgAt cfg q).enTx}, en_rx {boolTxt (cfgAt cfg q).enRx}): " ++
            ", ".intercalate (changedFields (cfgAt prev q) (cfgAt cfg q)))
    | .portMap => "; ".intercalate (portMapBroken p cfg)
    | .ptxAnswer =>
        answerDetail p cfg (x.ptx_req_vld, x.ptx_req_port) st.reqHist x.ptx_vld x.ptx_port
    | .rxIntDrop =>
        let rxc := (List.range p.NUM_SEG).filter fun s =>
          x.rxc_vld && x.rxc_seg_vld.getLsbD s && x.rxc_eop.getLsbD s &&
            (lane x.rxc_err_cause s).getLsbD Cause.INT_DROP.bit
        let stat := (List.range statRxLanes).filter fun i =>
          x.stat_rx_vld.getLsbD i && (lane x.stat_rx_cause i).getLsbD Cause.INT_DROP.bit
        "; ".intercalate (
          (if rxc.isEmpty then [] else
            [s!"INT_DROP on IF-RXC port {x.rxc_port.toNat} EOP segment(s) {rxc}"]) ++
          (if stat.isEmpty then [] else [s!"INT_DROP on STAT-RX lane(s) {stat}"]) ++
          (if x.stat_rxd_vld && x.stat_rxd_n_lost != 0 then
            [s!"STAT-RXD reports {x.stat_rxd_n_lost.toNat} packet(s) lost (stat_rxd_n_lost)"]
           else []))
    | .rxcEmptyBeat =>
        s!"IF-RXC beat for port {x.rxc_port.toNat} with rxc_vld = 1 and no valid segment " ++
          "(rxc_seg_vld = 0): an empty beat is driven with rxc_vld = 0 (D16, REQ-TOP-015)"
    | _ => ""
  s!"cycle {st.cycle}: {causeName c}: {detail}"

/-! ## Step -/

def step (p : Params) (state : State p) (input : CycleInput p) :
    Vera.TestBench.StepResult (State p) (Produced p) ErrorCause :=
  let cfg := cfgOf p input
  let errors := stepErrors p state input cfg
  { state := { prevCfg := some cfg
               reqHist := ((input.ptx_req_vld, input.ptx_req_port) :: state.reqHist).take (histLen p)
               prxHist := ((input.prx_vld, input.prx_port) :: state.prxHist).take (histLen p)
               cycle := state.cycle + 1
               prevBp := some input.txc_bp }
    output := { cfg
                txSop := txSopOf input
                ptxStart := ptxStartOf p input
                prxStart := prxStartOf p input
                rxcSop := rxcSopOf input
                cfgMap := cfgMapOf p state.prevCfg cfg
                calendar := calendarNow p state input cfg
                cfgChange := fun q => cfgChangeOf state.prevCfg cfg q.val
                bpChange := fun q => bpChangeOf cfg state.prevBp input.txc_bp q.val
                statTxw := fun j => statTxwOf input.stat_txw_vld input.stat_txw_port input.stat_txw_kind j.val
                statTxr := fun j => statTxrOf input.stat_txr_vld input.stat_txr_port input.stat_txr_kind
                  input.stat_txr_mc input.stat_txr_bc j.val
                statRxd := statRxdOf input.stat_rxd_vld input.stat_rxd_port input.stat_rxd_n_runt
                  input.stat_rxd_n_dis
                errTxw := errTxOf input.err_txw_vld input.err_txw_port input.err_txw_code
                errTxr := fun j => errTxOf (input.err_txr_vld.getLsbD j.val) (lane input.err_txr_port j.val)
                  (lane input.err_txr_code j.val)
                errRx := fun j => errRxOf (input.err_rx_vld.getLsbD j.val) (lane input.err_rx_port j.val)
                  (lane input.err_rx_code j.val)
                errCore := errRxOf input.err_core_vld input.err_core_port input.err_core_code }
    errors
    messages := errors.map (message p state input cfg) }

/-- No clause of this monitor is judged at the end. -/
def finish (_p : Params) (_state : State _p) :
    Vera.TestBench.FinishResult ErrorCause :=
  { errors := []
    messages := [] }

def implementation (p : Params) : Implementation p where
  State := State p
  init := init p
  idle := idle p
  step := step p
  finish := finish p

end mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Impl.BoundaryMonitor
