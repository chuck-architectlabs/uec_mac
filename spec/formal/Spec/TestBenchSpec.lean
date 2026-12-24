import mac_top_pack_unpack_pilot.spec.formal.Spec.DesignSpec
import Vera2.TestBench.Check

/-!
# Pilot B: testbench architecture

Five components, each in one domain. The activation monitor decodes the
resets, judges the build and judges A3's reset rule (spec <a3>: both global
resets asserted together and deasserted in the same cycle). The boundary monitor decodes the configuration,
marks the transaction-start events and judges the clauses that read signals
and configuration only. The TX model runs D1 to D10, judges the TX clauses and
the assumptions it measures (A2, the A8 enable rule on TX) and marks the
IF-PTX slot-use events; the RX model runs D11 to D16, judges the RX clauses
(the RX pipeline delay candidates of rxc_port, the beats and REQ-TOP-018
among them), the A5 in-frame and rate rules and the A8 enable rule on RX, and
marks the IF-RXC slot-delay events. The models also judge the ERR and STAT events
(spec <check-error-events>, <statistics>): ERR-TX and STAT-TX in the TX model,
ERR-RX, mac_core's error lane, STAT-RX and STAT-RXD in the RX model. The debug
monitor computes the waveform debug rows (display only, no clause), the
`rxcPair` and `prxBucket` rows from the RX model's step. The
tracker events and the coverage events (`config.py`) are exported: the
boundary monitor marks the configuration, calendar, STAT and ERR observations,
the TX model the beat, frame, start, answer and skipped-slot observations, the
RX model the frame, IF-PRX cycle, beat and latency observations.
-/

namespace mac_top_pack_unpack_pilot.spec.formal

inductive Component where
  | activationMonitor
  | boundaryMonitor
  | txModel
  | rxModel
  | debugMonitor
  deriving Repr

inductive ErrorCause where
  /-- The build is not legal (spec <build-parameters>). -/
  | parameters
  /-- A3 broken (spec <a3>, <sig-rst-txc-n-rst-core-n>): rst_txc_n and
  rst_core_n differ in a cycle: not asserted together, or not deasserted in the
  same cycle. -/
  | resetSplit
  /-- A1 broken (spec <a1>): an illegal client TX beat. -/
  | clientBeat
  /-- A2 broken (spec <a2>): a client beat that does not fit its port's region.
  Waived in the overflow runs (card 12, spec <card-12>; card 22's overflow
  item, spec <card-22>). -/
  | clientOverflow
  /-- A4 broken (spec <a4>): a PCS TX request for a port id out of range, or
  over the port's rate. -/
  | ptxRequest
  /-- A4 broken (spec <a4>, <sig-ptx-req-port>): ptx_req_port names an id inside
  a port of the map's range, or a request names an id outside the port map
  (an unowned slot). -/
  | ptxReqPort
  /-- A5 broken (spec <a5>): an IF-PRX slot for a port id out of range, or
  valid cycles over the port's rate. -/
  | prxCycle
  /-- A5 broken (spec <a5>, <sig-prx-port>, <conv-port-map>): an IF-PRX slot names
  an id inside a port of the map's range, or a valid cycle names an id outside
  the port map (an unowned slot). -/
  | prxSlot
  /-- A5 broken (spec <a5>): an invalid IF-PRX cycle inside a frame. -/
  | prxGap
  /-- A5 broken (spec <a5>, <req-top-017>): a port's frames exceed the rate
  rule: the frames of a window of n of its slots, each counted as 8 + L + 12
  bytes, total more than (n + G) × 8 × OUT_N. -/
  | prxRate
  /-- A7 broken (spec <a7>): a read returned other than the word written. -/
  | ramReturn
  /-- A8 broken (spec <a8>): a field changed while its port was enabled in a
  direction it affects. -/
  | configChange
  /-- A8 broken (spec <a8>, <configuration-p2>, <conv-port-map>): the port map
  is not legal, misses an enabled port, or an enabled port's field is out of
  range. -/
  | portMap
  /-- A8 broken (spec <a8>): cfg_port_en_tx cleared before the port's TX traffic
  drained, or cleared or set during a frame of the port on IF-PTX. -/
  | txEnableChange
  /-- A8 broken (spec <a8>): cfg_port_en_rx cleared before the port's RX traffic
  drained, or set during a frame of the port on IF-PRX. -/
  | rxEnableChange
  /-- D10, REQ-TOP-015 (spec <d10>, <req-ptx-001>, <req-top-015>, <sig-ptx-port>):
  a request not answered, an answer with no request, or ptx_port other than
  ptx_req_port of PCS_RTN_DLY cycles before, after the first PCS_RTN_DLY cycles
  following the global reset. -/
  | ptxAnswer
  /-- IF-RAM writes differ from the beats' packets, in beat order per port
  (spec <req-ram-001>, <req-ram-002>). -/
  | ramWrite
  /-- REQ-PCK-007, E4 (spec <req-pck-007>): a beat that fits dropped (left
  unwritten, or only its headroom write), a beat that does not fit written
  whole, or an overflow beat with a packet open and no headroom write; fit is
  judged by the occupancy at the cycle the beat's words are written. -/
  | txOverflow
  /-- IF-RAM reads out of order, of unwritten, overwritten or skipped words
  (spec <req-ram-003>, <req-ram-004>). -/
  | ramRead
  /-- IF-RAM reads of one cycle in more than one port's region: TXRD issues one
  read command a cycle (spec <txrd-rd-vld-rd-port-rd-nw>, <errtx-uerr>). -/
  | ramReadPort
  /-- An IF-PTX column is not D5 (spec <d5>, <req-top-002>). -/
  | ptxEncoding
  /-- A gap shorter than D6 allows (spec <d6>, <req-top-003>). -/
  | ptxGap
  /-- A frame started before its packet was sendable (spec <d7>). -/
  | ptxStart
  /-- A frame differs from its packet (spec <req-top-001>). -/
  | ptxFrame
  /-- A frame under 64 bytes or over cfg_max_pkt_bytes, or over
  cfg_max_pkt_bytes + 8 × SEG_W for a forced end (spec <req-ptx-003>). -/
  | ptxFrameLength
  /-- A frame cut other than by D8, or of a packet the client did not pause
  (spec <d8>, <req-top-005>). -/
  | ptxUnderrun
  /-- A packet unsent or a frame unfinished at the end (spec <req-top-001>,
  <req-top-007>). -/
  | txIncomplete
  /-- A STAT-TX event with a bad port or kind
  (spec <stat-tx-statistics-events-from-tx-pack-t>). -/
  | statTxEvent
  /-- A STAT-TX event other than the model's next on its side, in a field
  (spec <statistics>, <stat-tx-statistics-events-from-tx-pack-t>). -/
  | statTxMismatch
  /-- STAT-TX events missing or extra at the end (spec <statistics>). -/
  | statTxIncomplete
  /-- An ERR-TX event with a bad port or code, or too many in a cycle
  (spec <err-tx-and-err-rx-error-events-to-csr-mo>). -/
  | errTxEvent
  /-- An ERR-TX event other than the model's next one, a UERR early or with the
  wrong addr (one per cycle, the first word in word order), or a TXRD_ORDER
  (spec <check-error-events>, <errtx-uerr>). -/
  | errTxMismatch
  /-- ERR-TX events missing or extra at the end (spec <check-error-events>). -/
  | errTxIncomplete
  /-- An IF-RXC beat breaks D16 or REQ-TOP-010 (spec <d16>, <req-top-010>). -/
  | rxcBeat
  /-- rxc_vld = 1 on a beat with no valid segment (spec <d16>, <req-top-015>). -/
  | rxcEmptyBeat
  /-- rxc_port is prx_port delayed by no constant RX pipeline delay in 0..15
  (spec <sig-rxc-port>, <d16>, <req-top-015>). -/
  | rxcPort
  /-- No RX pipeline delay that explains rxc_port also explains the beats: a
  beat ahead of its paired IF-PRX cycle's bytes, a beat on a slot outside the
  port map included (spec <d16>, <conv-port-map>). -/
  | rxcCalendar
  /-- No RX pipeline delay that explains rxc_port and the beats has every
  segment on IF-RXC by its port's beat for the second of its slots after the
  IF-PRX cycle holding its last byte (REQ-TOP-018, RX delivery,
  spec <req-top-018>). -/
  | rxcLate
  /-- An IF-RXC packet differs from D_p (spec <req-top-008>). -/
  | rxPacket
  /-- A delivered packet missing on IF-RXC at the end (spec <req-top-008>). -/
  | rxIncomplete
  /-- INT_DROP or a lost packet reported (spec <req-top-009>). -/
  | rxIntDrop
  /-- A STAT-RX or STAT-RXD event with a bad port or count
  (spec <stat-rx-statistics-events-from-rx-unpack>,
  <stat-rxd-counts-of-frames-with-no-rxdesc>). -/
  | statRxEvent
  /-- A STAT-RX event or STAT-RXD record other than the model's next, in a field
  (spec <statistics>). -/
  | statRxMismatch
  /-- STAT-RX events or STAT-RXD records missing or extra at the end
  (spec <statistics>). -/
  | statRxIncomplete
  /-- An ERR-RX event with a bad port or code
  (spec <err-tx-and-err-rx-error-events-to-csr-mo>). -/
  | errRxEvent
  /-- An ERR-RX event other than the model's next one (spec <check-error-events>). -/
  | errRxMismatch
  /-- ERR-RX events missing or extra at the end (spec <check-error-events>). -/
  | errRxIncomplete
  deriving Repr

namespace Operational

def Clause.owner : Clause → Component
  | .ptxRequestsLegal | .ptxReqPortLegal | .prxCyclesLegal | .prxSlotPortLegal | .configQuasiStatic
  | .portMapLegal | .ptxAnswersRequests | .rxNoIntDrop | .rxcVldOnlySegments => .boundaryMonitor
  | .clientBeatsLegal | .clientBeatsFitRegion | .txEnableChangesWhenDrained | .ramReturnsWritten
  | .ramWritesMatchBeats | .txOverflowOnlyBeyondA2 | .ramReadsInOrder | .ramReadsOnePort
  | .ptxColumnsEncoded
  | .ptxGapsFollowDic | .ptxFramesStartSendable | .ptxFramesMatchPackets
  | .ptxFrameLengthLegal | .ptxUnderrunLegal | .txFramesComplete | .statTxEventsLegal
  | .statTxEventsMatch | .statTxEventsComplete | .errTxEventsLegal | .errTxEventsMatch
  | .errTxEventsComplete => .txModel
  | .prxNoGapInFrame | .prxFramesWithinRate | .rxEnableChangesWhenDrained | .rxcBeatsWellFormed
  | .rxcPortFollowsPrx | .rxcBeatsFollowCalendar | .rxcSegmentsInTime | .rxPacketsMatchFrames
  | .rxPacketsComplete | .statRxEventsLegal | .statRxEventsMatch | .statRxEventsComplete
  | .errRxEventsLegal | .errRxEventsMatch | .errRxEventsComplete => .rxModel

def Clause.errorCause : Clause → ErrorCause
  | .clientBeatsLegal => .clientBeat
  | .clientBeatsFitRegion => .clientOverflow
  | .ptxRequestsLegal => .ptxRequest
  | .ptxReqPortLegal => .ptxReqPort
  | .prxCyclesLegal => .prxCycle
  | .prxSlotPortLegal => .prxSlot
  | .prxNoGapInFrame => .prxGap
  | .prxFramesWithinRate => .prxRate
  | .ramReturnsWritten => .ramReturn
  | .configQuasiStatic => .configChange
  | .portMapLegal => .portMap
  | .txEnableChangesWhenDrained => .txEnableChange
  | .rxEnableChangesWhenDrained => .rxEnableChange
  | .ptxAnswersRequests => .ptxAnswer
  | .ramWritesMatchBeats => .ramWrite
  | .txOverflowOnlyBeyondA2 => .txOverflow
  | .ramReadsInOrder => .ramRead
  | .ramReadsOnePort => .ramReadPort
  | .ptxColumnsEncoded => .ptxEncoding
  | .ptxGapsFollowDic => .ptxGap
  | .ptxFramesStartSendable => .ptxStart
  | .ptxFramesMatchPackets => .ptxFrame
  | .ptxFrameLengthLegal => .ptxFrameLength
  | .ptxUnderrunLegal => .ptxUnderrun
  | .txFramesComplete => .txIncomplete
  | .statTxEventsLegal => .statTxEvent
  | .statTxEventsMatch => .statTxMismatch
  | .statTxEventsComplete => .statTxIncomplete
  | .errTxEventsLegal => .errTxEvent
  | .errTxEventsMatch => .errTxMismatch
  | .errTxEventsComplete => .errTxIncomplete
  | .rxcBeatsWellFormed => .rxcBeat
  | .rxcVldOnlySegments => .rxcEmptyBeat
  | .rxcPortFollowsPrx => .rxcPort
  | .rxcBeatsFollowCalendar => .rxcCalendar
  | .rxcSegmentsInTime => .rxcLate
  | .rxPacketsMatchFrames => .rxPacket
  | .rxPacketsComplete => .rxIncomplete
  | .rxNoIntDrop => .rxIntDrop
  | .statRxEventsLegal => .statRxEvent
  | .statRxEventsMatch => .statRxMismatch
  | .statRxEventsComplete => .statRxIncomplete
  | .errRxEventsLegal => .errRxEvent
  | .errRxEventsMatch => .errRxMismatch
  | .errRxEventsComplete => .errRxIncomplete

end Operational

def testBenchSpec : Vera.TestBench.Spec designSpec where
  Component := Component
  ErrorCause := ErrorCause
  clauses
    | .global =>
      { owner := fun
          | .paramsWellFormed | .resetsTogether => .activationMonitor
        errorCause := fun
          | .paramsWellFormed => .parameters
          | .resetsTogether => .resetSplit }
    | .operational =>
      { owner := Operational.Clause.owner
        errorCause := Operational.Clause.errorCause }
    | .reset => ⟨nofun, nofun⟩
  eventOwner
    | .ptxSlot | .txBeat | .txEop | .txFrame | .txStart | .ptxSkip | .ptxAnswer => .txModel
    | .rxcSlot | .rxEnd | .prxCycle | .rxcBeat | .rxcEop | .rxSopLatency => .rxModel
    | _ => .boundaryMonitor
  -- The tracker and coverage events, sampled for coverage and performance
  -- metrics (config.py); their payloads flatten to Bool, BitVec and Nat.
  isExported
    | _ => true
  wireOwner
    | .operationalActive | .resetActive => .activationMonitor
    | .cfg => .boundaryMonitor
    | .txIn | .txStep => .txModel
    | .rxIn | .rxStep => .rxModel
    | .ptxCols | .prxCols | .ptxFrames | .prxFrames | .txcSegs | .rxcSegs | .rxcPair | .prxBucket =>
      .debugMonitor
  stateOwner
    | .tx => .txModel
    | .rx => .rxModel
    | .dbg => .debugMonitor

#veraTestBenchCheck testBenchSpec

end mac_top_pack_unpack_pilot.spec.formal
