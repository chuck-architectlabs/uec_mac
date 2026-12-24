import Vera2.Design.Derive

/-!
# CRC engine (Pilot A) types and interfaces

A shared CRC-32 block on a 128-byte bus shared by 8 channels. Each frame's
result (its CRC over all valid bytes except the last 4, and an error bit saying
whether those 4 FCS bytes differ from it) is presented `LAT` cycles after the
beat that holds its EOP, aligned with `out_ch`, which is `in_ch` delayed by
`LAT` cycles. Each channel has its own reset bit.

`LAT` is one constant of the design, at most 2, and not a parameter: the
contract holds on a trace when one `LAT` of at most 2 explains every result and
`out_ch` (D7, REQ-CRC-007, REQ-CRC-014).

Data only: parameters, model values, and the four Vera2 interfaces. The
reference semantics (D1 to D8) live in `Reference.lean`, the obligations in
`Global.lean`, and the contract in `DesignSpec.lean`.
-/

namespace eth_mac_crc_pilot.spec.formal

/-! ## Parameters -/

/-- Elaboration parameters: none. The block has no configuration, and `LAT`
is a property of the design that the contract quantifies over, not a
parameter (D7). -/
structure Params where
  deriving DecidableEq, Repr

/-- Parameter values collateral generation elaborates against. -/
def defaultParams : Params := {}

/-- Bytes in one beat of the input bus. -/
abbrev beatBytes : Nat := 128

/-- Channels sharing the bus. -/
abbrev numChannels : Nat := 8

/-- Result ports, each with its own error bit. -/
abbrev numPorts : Nat := 2

/-- Largest `LAT` the block may have (REQ-CRC-014). -/
abbrev maxLat : Nat := 2

/-- A candidate value of `LAT`: 0 to `maxLat` cycles. -/
abbrev Lat := Fin (maxLat + 1)

/-- Minimum frame length in valid bytes, FCS included (A3). -/
abbrev minFrameBytes : Nat := 64

/-- Bytes in a word. Every SOP is on the first byte of a word (A3) and every
hole is exactly one word (A5); byte 127 starts word 0, so a word starts at wire
position `8k`. -/
abbrev wordBytes : Nat := 8

/-- The period of the slot calendar that drives `in_ch` (A2). -/
abbrev calendarSlots : Nat := 8

/-- Correctness domains. Reset is per channel, so no cycle is in or out of
reset for the whole block: every obligation is judged on every cycle, and the
modeled state applies each channel's reset to that channel alone. -/
inductive Domain where
  | global
  deriving Repr

/-! ## Model types -/

/-- One byte of a beat (D1): its data and its `in_valid`, `in_sop`, and
`in_eop` bits. -/
structure Entry where
  data : BitVec 8
  valid : Bool
  sop : Bool
  eop : Bool
  deriving DecidableEq, Repr, Inhabited

/-- The result of one frame: its CRC (D5) and its error flag (D6). -/
structure FrameResult where
  crc : BitVec 32
  err : Bool
  deriving DecidableEq, Repr, Inhabited

/-- The frames that ended in one beat, on the beat's channel, in port order
(D8). -/
structure FrameEnding where
  ch : BitVec 3
  results : List FrameResult
  deriving DecidableEq, Repr, Inhabited

/-- What the contract remembers about one channel between its beats. -/
structure ChannelState where
  /-- The valid bytes of the channel's open frame so far, in wire order, or
  `none` when no frame is open (D3). -/
  openFrame : Option (List (BitVec 8))
  deriving DecidableEq, Repr, Inhabited

/-- One cycle of the input bus, as sampled from the pins. -/
structure RawBeat where
  ch : BitVec 3
  data : BitVec (8 * beatBytes)
  valid : BitVec beatBytes
  sop : BitVec beatBytes
  eop : BitVec beatBytes
  deriving DecidableEq, Repr, Inhabited

/-- One cycle of the inputs that the channel state follows: the reset bits and
the beat. -/
structure BusCycle where
  rstN : BitVec numChannels
  beat : RawBeat
  deriving DecidableEq, Repr, Inhabited

/-- Coverage view of one frame ending: the frame's shape where it ends. -/
structure EndingCov where
  /-- Valid bytes of the frame, its 4 FCS bytes included. -/
  len : Nat
  /-- The frame's error flag (D6). -/
  err : Bool
  /-- Wire position of the frame's EOP byte in the beat: 0 for byte 127, the
  first on the wire, to 127 for byte 0. -/
  eopPos : Nat
  /-- How many of the frame's 4 FCS bytes are in this beat, 1 to 4. Below 4 the
  FCS field straddles two beats. -/
  fcsInBeat : Nat
  /-- The frame's SOP is in this beat: the whole frame is in one beat. -/
  startedInBeat : Bool
  deriving DecidableEq, Repr, Inhabited

/-- One beat read against its channel's open frame (D1 to D6), with the input
assumptions it breaks. -/
structure BeatParse where
  /-- The beat's channel, `in_ch`. -/
  ch : Fin numChannels
  /-- The beat is ignored: its channel is in reset this cycle. An ignored beat
  changes no frame and is not judged by A1 to A5. -/
  ignored : Bool
  /-- The channel's open frame after the beat. -/
  openAfter : Option (List (BitVec 8))
  /-- Results of the frames that end in the beat, highest EOP byte first. -/
  endings : List FrameResult
  /-- A3: a byte has `sop` while a frame is open. -/
  sopInFrame : Bool
  /-- A3: a valid byte outside any frame. -/
  validOutsideFrame : Bool
  /-- A3: a frame ends with fewer than 64 valid bytes. -/
  shortFrame : Bool
  /-- A3: a valid `sop` byte is not the first byte of a word. -/
  sopUnaligned : Bool := false
  /-- A5: the invalid in-frame entries of a non-idle beat are not exactly one
  aligned word: two or more runs, or a run that does not start on a word's
  first byte or is not 8 entries long. -/
  holeViolation : Bool
  /-- Coverage: the shape of each frame that ends in the beat, in the order of
  `endings`. -/
  endingShapes : List EndingCov := []
  /-- Coverage: valid entries in the beat. -/
  validBytes : Nat := 0
  /-- Coverage: valid `sop` entries in the beat, the frames it starts. -/
  starts : Nat := 0
  /-- Coverage: invalid in-frame entries in the beat, its hole bytes (A5). -/
  holeBytes : Nat := 0
  /-- Coverage: the beat's first entry is a hole byte. -/
  holeAtStart : Bool := false
  /-- Coverage: the beat's last entry is a hole byte. -/
  holeAtEnd : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- Coverage view of one cycle's beat, against its channel's state. -/
structure BeatCov where
  /-- The beat's channel, `in_ch`. -/
  ch : BitVec 3
  /-- The channel is in reset: the beat is ignored. -/
  ignored : Bool
  /-- Some `in_valid` bit is set, whether or not the beat is ignored. -/
  carriesData : Bool
  /-- The channel had a frame open entering the cycle. -/
  openBefore : Bool
  /-- The channel has a frame open after the beat. -/
  openAfter : Bool
  /-- Valid entries in the beat; 0 when it is ignored. -/
  validBytes : Nat
  /-- Frames that start in the beat. -/
  starts : Nat
  /-- Frames that end in the beat. -/
  endings : Nat
  /-- Hole bytes in the beat (A5). -/
  holeBytes : Nat
  /-- Where the hole is: 0 no hole, 1 at the beat's start, 2 inside it, 3 at its
  end. -/
  holeAt : Nat
  deriving DecidableEq, Repr, Inhabited

/-- Coverage view of a cycle on which some channel is in reset. -/
structure ResetCov where
  /-- Channels in reset. -/
  count : Nat
  /-- A channel in reset had a frame open: the reset cuts it (D2). -/
  cutsFrame : Bool
  /-- A channel in reset ended frames on the previous cycle, so the reset drops
  their results when `LAT` is 2 (D7, REQ-CRC-011). -/
  dropsResults : Bool
  deriving DecidableEq, Repr, Inhabited

/-- Coverage view of the frames that end in one beat, on the beat's cycle. -/
structure EndingOutcome where
  /-- The beat's channel. -/
  ch : BitVec 3
  /-- The results, in port order (D8). -/
  results : List FrameResult
  /-- How many: 1 or 2. -/
  count : Nat
  /-- The error flag of the result for port 0. -/
  err0 : Bool
  /-- The error flag of the result for port 1; false when there is none. -/
  err1 : Bool
  /-- Slots the channel owns in the 8-slot calendar, 1 to 8, counted over the
  last 8 cycles; 0 before cycle 7. -/
  slotsOwned : Nat
  deriving DecidableEq, Repr, Inhabited

/-! ## Interfaces -/

/-- The block boundary, pin for pin as the Interface section lists it. There
is no ready signal in either direction. -/
structure Signals (N : Nat) (_p : Params) where
  /-- Synchronous, active-low reset, one bit per channel: bit `c` resets
  channel `c` only. -/
  rst_n : Protocols.Physical.In (Temporal.Trace N (BitVec numChannels))
  /-- Channel that owns this cycle's slot. -/
  in_ch : Protocols.Physical.In (Temporal.Trace N (BitVec 3))
  /-- Packet bytes; byte `b` is `in_data[8b+7:8b]`. -/
  in_data : Protocols.Physical.In (Temporal.Trace N (BitVec (8 * beatBytes)))
  /-- Bit `b`: byte `b` is part of a frame. -/
  in_valid : Protocols.Physical.In (Temporal.Trace N (BitVec beatBytes))
  /-- Bit `b`: byte `b` is the first byte of a frame. -/
  in_sop : Protocols.Physical.In (Temporal.Trace N (BitVec beatBytes))
  /-- Bit `b`: byte `b` is the last byte of a frame, the last FCS byte. -/
  in_eop : Protocols.Physical.In (Temporal.Trace N (BitVec beatBytes))
  /-- `in_ch` delayed by `LAT` cycles. -/
  out_ch : Protocols.Physical.Out (Temporal.Trace N (BitVec 3))
  /-- Bit `p`: result port `p` carries a result this cycle. -/
  out_valid : Protocols.Physical.Out (Temporal.Trace N (BitVec numPorts))
  /-- Bits `[32p+31:32p]` (`out_crc[p]`): the CRC of the frame on port `p`. -/
  out_crc : Protocols.Physical.Out (Temporal.Trace N (BitVec (32 * numPorts)))
  /-- Bit `p`: the FCS bytes of the frame on port `p` differ from its CRC. -/
  out_err : Protocols.Physical.Out (Temporal.Trace N (BitVec numPorts))
  deriving Vera.Design.SignalsInterface

/-- Cycle-local values. -/
structure Wires (N : Nat) (_p : Params) where
  /-- Each cycle's beat read against its channel's open frame. -/
  beat : Temporal.Trace N BeatParse
  deriving Vera.Design.WiresInterface

/-- Transactions. -/
structure Events (N : Nat) (_p : Params) where
  /-- The frames that end in a beat (D3), on the beat's cycle `t_e`, with their
  results in port order (D8). -/
  framesEnded : Temporal.EventTrace N FrameEnding
  /-- For each candidate `LAT`, the results the block must present on each
  cycle `u` if its `LAT` is that value: those of the frames that ended on cycle
  `u - LAT`, unless their channel is reset on a cycle from `u - LAT` up to
  `u - 1` (D7, REQ-CRC-011). -/
  resultsDue : Lat → Temporal.EventTrace N (List FrameResult)
  /-- Coverage: the frames that end in a beat, with the slots their channel
  owns in the calendar. -/
  endingOutcome : Temporal.EventTrace N EndingOutcome
  /-- Coverage: every cycle's beat, against its channel's state. -/
  beatObserved : Temporal.EventTrace N BeatCov
  /-- Coverage: the shape of the frame whose result goes to port `p`, on the
  cycle its beat ends it. -/
  portEnding : Fin numPorts → Temporal.EventTrace N EndingCov
  /-- Coverage: a cycle on which some channel is in reset. -/
  channelsReset : Temporal.EventTrace N ResetCov
  /-- Slots that `in_ch`'s channel owns among the last 8 cycles, from cycle 7
  on (A2). -/
  slotsOwned : Temporal.EventTrace N Nat
  deriving Vera.Design.EventsInterface

/-- Modeled state: each channel's open frame. -/
structure State (N : Nat) (_p : Params) where
  channels : Temporal.StateTrace N (Vector ChannelState numChannels)
  deriving Vera.Design.StateInterface

end eth_mac_crc_pilot.spec.formal
