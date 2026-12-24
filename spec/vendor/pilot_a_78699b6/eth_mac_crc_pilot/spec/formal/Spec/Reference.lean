import eth_mac_crc_pilot.spec.formal.Spec.Types

/-!
# Reference semantics (D1 to D6)

Pure, cycle-local functions: how a beat splits into entries, how a channel's
entries form frames, and the CRC and error flag of each frame. They assert
nothing; the obligations are in `Global.lean`.
-/

namespace eth_mac_crc_pilot.spec.formal

/-! ## D5: CRC-32 -/

/-- The IEEE 802.3 generator polynomial of clause 3.2.9. -/
def crcPolynomial : BitVec 32 := 0x04C11DB7#32

/-- One byte into the CRC register, bit 0 first (clause 3.3). Bit 0 of the
register holds the `x^31` term, so the polynomial is applied bit-reversed. -/
def crc32Byte (crc : BitVec 32) (byte : BitVec 8) : BitVec 32 :=
  (List.range 8).foldl
    (fun c i =>
      let shifted := c >>> 1
      if c.getLsbD 0 != byte.getLsbD i then shifted ^^^ crcPolynomial.reverse
      else shifted)
    crc

/-- D5: the CRC-32 of a byte sequence: initial value `0xFFFFFFFF`, bit 0 of
each byte first, final XOR `0xFFFFFFFF`. Equals `zlib.crc32`. -/
def crc32 (bytes : List (BitVec 8)) : BitVec 32 :=
  bytes.foldl crc32Byte 0xFFFFFFFF#32 ^^^ 0xFFFFFFFF#32

/-- The standard CRC-32 check value: `zlib.crc32(b"123456789")`. -/
example : crc32 ("123456789".toList.map fun c => BitVec.ofNat 8 c.toNat) =
    0xCBF43926#32 := by native_decide

/-! ## D4, D6: FCS field and error flag -/

/-- D4: four bytes read as a 32-bit value, the first byte least significant. -/
def fcsValue (bytes : List (BitVec 8)) : BitVec 32 :=
  bytes.foldr (fun byte acc => (acc <<< 8) ||| byte.setWidth 32) 0#32

/-- D4 to D6: the result of a frame whose valid bytes are `v`. `K` is `v`
without its last 4 bytes, `F` is those 4 bytes, and the error flag is set when
`F` differs from `crc32 K`. -/
def frameResult (v : List (BitVec 8)) : FrameResult :=
  let crc := crc32 (v.take (v.length - 4))
  { crc, err := fcsValue (v.drop (v.length - 4)) != crc }

/-- A frame "123456789" followed by its correct FCS, least significant byte
first. -/
private def checkFrame : List (BitVec 8) :=
  ("123456789".toList.map fun c => BitVec.ofNat 8 c.toNat)
    ++ [0x26#8, 0x39#8, 0xF4#8, 0xCB#8]

/-- The FCS byte order of D4 agrees with D6 and with the P1 residue: a correct
FCS gives no error, and the CRC over the whole frame is `0x2144DF1C`. -/
example : (frameResult checkFrame).err = false ∧ crc32 checkFrame = 0x2144DF1C#32 := by
  native_decide

/-! ## D1: beat -/

/-- D1: the entries of a beat, byte 127 first (first on the wire) down to
byte 0. -/
def beatEntries (data : BitVec (8 * beatBytes))
    (valid sop eop : BitVec beatBytes) : List Entry :=
  (List.range beatBytes).reverse.map fun b =>
    { data := data.extractLsb' (8 * b) 8
      valid := valid.getLsbD b
      sop := sop.getLsbD b
      eop := eop.getLsbD b }

/-- The channel that owns a slot, as an index. -/
def channelOf (ch : BitVec 3) : Fin numChannels :=
  ⟨ch.toNat, ch.isLt⟩

/-! ## D2, D3: frames, and the A3 and A5 checks -/

/-- The parser's position within one beat. -/
structure ParseAcc where
  frame : Option (List (BitVec 8))
  /-- Results of frames ended so far in the beat, in wire order. -/
  endings : List FrameResult := []
  /-- Length of the invalid in-frame run that the latest entry is part of, or
  0 after a valid entry or outside a frame. -/
  run : Nat := 0
  /-- Invalid in-frame runs started so far in the beat. -/
  runs : Nat := 0
  sopInFrame : Bool := false
  sopUnaligned : Bool := false
  validOutsideFrame : Bool := false
  shortFrame : Bool := false
  holeViolation : Bool := false
  /-- Coverage: wire position of the next entry, 0 for byte 127. -/
  pos : Nat := 0
  /-- Coverage: valid bytes of the open frame in this beat so far. -/
  inBeat : Nat := 0
  /-- Coverage: the open frame started in this beat. -/
  startedHere : Bool := false
  /-- Coverage: shapes of the frames ended so far in the beat, in wire order. -/
  endingShapes : List EndingCov := []
  validBytes : Nat := 0
  starts : Nat := 0
  holeBytes : Nat := 0
  holeAtStart : Bool := false

/-- D3: one entry of the channel stream. Invalid entries belong to no frame;
a valid `sop` entry opens a frame, a valid entry extends the open one, and a
valid `eop` entry ends it. A valid `sop` entry must be the first byte of a word
(A3). An invalid entry while a frame is open is in-frame: A5 allows the beat at
most one run of them, exactly one word: it starts on a word's first byte and the
next valid entry comes 8 entries later. -/
def parseEntry (a : ParseAcc) (e : Entry) : ParseAcc :=
  let a :=
    if !e.valid then
      if a.frame.isSome then
        let starting := a.run = 0
        let runs := if starting then a.runs + 1 else a.runs
        let run := a.run + 1
        { a with run, runs
                 holeViolation := a.holeViolation || runs > 1 || run > wordBytes ||
                   (starting && a.pos % wordBytes != 0)
                 holeBytes := a.holeBytes + 1
                 holeAtStart := a.holeAtStart || a.pos == 0 }
      else a
    else
      let a := { a with run := 0, validBytes := a.validBytes + 1
                        holeViolation := a.holeViolation || (a.run > 0 && a.run != wordBytes) }
      let a :=
        if e.sop then
          { a with frame := some [e.data], sopInFrame := a.sopInFrame || a.frame.isSome
                   sopUnaligned := a.sopUnaligned || a.pos % wordBytes != 0
                   starts := a.starts + 1, inBeat := 1, startedHere := true }
        else
          match a.frame with
          | some bytes => { a with frame := some (bytes ++ [e.data]), inBeat := a.inBeat + 1 }
          | none => { a with validOutsideFrame := true }
      if e.eop then
        match a.frame with
        | some bytes =>
            let r := frameResult bytes
            { a with
              frame := none
              endings := a.endings ++ [r]
              endingShapes := a.endingShapes ++
                [{ len := bytes.length, err := r.err, eopPos := a.pos
                   fcsInBeat := min 4 a.inBeat, startedInBeat := a.startedHere }]
              shortFrame := a.shortFrame || bytes.length < minFrameBytes }
        | none => a
      else a
  { a with pos := a.pos + 1 }

/-- D1 to D6 for one beat of a channel whose open frame is `openFrame`. Each
beat is judged on its own (A5): invalid entries at its start continue an open
frame and those at its end precede the frame's next beat. A beat is 16 whole
words, so an aligned one-word hole never straddles two beats. An idle beat, with no valid byte,
changes nothing and breaks nothing. -/
def parseBeat (ch : Fin numChannels) (openFrame : Option (List (BitVec 8)))
    (valid : BitVec beatBytes) (entries : List Entry) : BeatParse :=
  if valid = 0 then
    { ch, ignored := false, openAfter := openFrame,
      endings := [], sopInFrame := false, validOutsideFrame := false,
      shortFrame := false, holeViolation := false }
  else
    let a := entries.foldl parseEntry { frame := openFrame }
    { ch
      ignored := false
      openAfter := a.frame
      endings := a.endings
      sopInFrame := a.sopInFrame
      sopUnaligned := a.sopUnaligned
      validOutsideFrame := a.validOutsideFrame
      shortFrame := a.shortFrame
      holeViolation := a.holeViolation
      endingShapes := a.endingShapes
      validBytes := a.validBytes
      starts := a.starts
      holeBytes := a.holeBytes
      holeAtStart := a.holeAtStart
      holeAtEnd := a.run > 0 }

/-! ## D2, D7, REQ-CRC-011: per-channel state and reset -/

/-- The reset bit of channel `c` is low: the channel is in reset. -/
def inReset (rstN : BitVec numChannels) (c : Fin numChannels) : Bool :=
  !rstN.getLsbD c.val

/-- D1 to D6 for one cycle's beat, read against the state of the beat's
channel. A beat of a channel in reset this cycle is ignored. -/
def BusCycle.parse (channels : Vector ChannelState numChannels) (i : BusCycle) :
    BeatParse :=
  let ch := channelOf i.beat.ch
  let st := channels.get ch
  if inReset i.rstN ch then
    { ch, ignored := true, openAfter := st.openFrame, endings := [], sopInFrame := false
      validOutsideFrame := false, shortFrame := false, holeViolation := false }
  else
    parseBeat ch st.openFrame i.beat.valid
      (beatEntries i.beat.data i.beat.valid i.beat.sop i.beat.eop)

/-- The state a reset leaves: no frame open. Every observation starts with a
reset (`startsInReset`), so it starts in this state. -/
def ChannelState.reset : ChannelState := { openFrame := none }

/-- Every channel just reset. -/
def ChannelState.initial : Vector ChannelState numChannels :=
  Vector.replicate numChannels ChannelState.reset

/-- One cycle. A beat that is not ignored replaces its channel's open frame.
Then every channel in reset this cycle has all its state cleared. Other
channels are untouched (D2). -/
def ChannelState.step (channels : Vector ChannelState numChannels)
    (i : BusCycle) : Vector ChannelState numChannels :=
  let beat := i.parse channels
  let channels :=
    if beat.ignored then channels
    else channels.set beat.ch { openFrame := beat.openAfter }
  Vector.ofFn fun c =>
    if inReset i.rstN c then ChannelState.reset
    else channels.get c

/-! ## Coverage views -/

/-- Where a beat's hole is: 0 no hole, 1 at the beat's start, 2 inside it, 3 at
its end. -/
def BeatParse.holeAt (b : BeatParse) : Nat :=
  if b.holeBytes = 0 then 0 else if b.holeAtStart then 1 else if b.holeAtEnd then 3 else 2

/-- The coverage view of a beat on channel `ch` with `in_valid` = `valid`,
parsed as `b` against the channel's state `st` entering the cycle. -/
def beatCov (ch : BitVec 3) (valid : BitVec beatBytes) (st : ChannelState) (b : BeatParse) :
    BeatCov :=
  { ch, ignored := b.ignored, carriesData := valid != 0
    openBefore := st.openFrame.isSome, openAfter := b.openAfter.isSome
    validBytes := b.validBytes, starts := b.starts
    endings := b.endings.length, holeBytes := b.holeBytes, holeAt := b.holeAt }

/-- The coverage view of a cycle with reset bits `rstN`, against the channel
states entering it and the channel whose frames ended on the previous cycle,
when some channel is in reset. -/
def resetCov (rstN : BitVec numChannels) (channels : Vector ChannelState numChannels)
    (endedBefore : Option (BitVec 3)) : Option ResetCov :=
  let inRst := (List.finRange numChannels).filter (inReset rstN)
  if inRst.isEmpty then none
  else some
    { count := inRst.length
      cutsFrame := inRst.any fun c => (channels.get c).openFrame.isSome
      dropsResults := inRst.any fun c => endedBefore.any fun ch => channelOf ch == c }

/-- The coverage view of the frames `e` that end in a beat, whose channel owns
`slotsOwned` slots in the calendar. -/
def EndingOutcome.of (e : FrameEnding) (slotsOwned : Nat) : EndingOutcome :=
  { ch := e.ch, results := e.results, count := e.results.length
    err0 := (e.results[0]?.map (·.err)).getD false
    err1 := (e.results[1]?.map (·.err)).getD false
    slotsOwned }

end eth_mac_crc_pilot.spec.formal
