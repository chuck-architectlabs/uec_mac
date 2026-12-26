# Pilot A CRC engine on short frames

HANDOFF_pilotB.md "Start here" item 6a, asked by Chuck on Dec 26 2026 (item 1): test the Pilot A CRC
engine, unchanged, on frames of 1 to 63 bytes (FCS included) split over two or more beats, mixed with good
frames on the same channel and on other channels, back to back and with gaps. Every frame of 64 bytes or
more must still get the right result and error bit; a short frame's own result is not judged. No MAC RTL.

The engine's spec (Pilot A, `spec/english/spec.typ` of eth_mac_crc_pilot) assumes no frame under 64
bytes (A3) and makes every output after one don't-care, so this tests behavior the spec leaves open.

## RTL under test (read only, not changed)

| Version | Repository and revision | Files (sha256, 16 hex) |
| --- | --- | --- |
| **Pilot A** (the one reported) | /home/chuck/eth_mac_crc_pilot (github.com/architect-chips/eth_mac_crc), master, **79ec255** "rtl: CRC-32 FCS engine, fold and undo, LAT = 2" (its RTL is unchanged through master's head f13df7e) | `results/pilotA_79ec255/rtl_version.txt` |
| Mint2 port (also run) | /home/chuck/eth_mac_crc_mint2, branch rtl-port, fb86381 "rtl: worst depth 15 -> 14 levels incl. scan" (79ec255's RTL ported, depth reworked: eth_mac_crc_pilot.sv and the new eth_crc_mul2.sv differ) | `results/mint2_fb86381/rtl_version.txt` |

`run.sh` takes the RTL with `git archive <rev> src/rtl Bender.yml` into `out/<tag>/rtl/` and compiles the
files Bender.yml lists, in its order, with Verilator 5.046 and `tb_crc.sv`.

## Bench

- `crc_short.py gen`: per channel a stream of frames packed beat by beat in the Pilot A bus rules (SOP on
  a word's first byte; the rest of an EOP's word invalid; at most one whole-word hole per beat inside a
  frame; idle beats anywhere, also inside frames; gaps of 0 to 20 words; in_ch from a periodic 8-slot
  calendar; all channels reset in the first cycle, results drained at the end). Only the length departs
  from the spec. `validate()` re-checks every generated beat against A1-A5 and D3 (all but the 64-byte
  minimum) and stops on any violation. Good frames: 64 to 4,096 bytes, weighted to 64-72 and 127-137;
  25-30 % with a wrong FCS (one bit flipped), so both error-bit values are judged.
- Short frames, mode `split`: 9 to 63 bytes, each forced over two or more beats of its channel: its first
  piece is the beat's last m whole words (8m < n), the rest from word 0 of the channel's next non-idle
  beat, with idle beats of the channel between (30 % chance each beat while the frame is open) and, on
  IN-8, IN-MIX and random calendars, other channels' beats between. Holes may fall in either piece, and
  short frames whose last 1-3 bytes are alone in the second beat put their FCS across the beat boundary.
  1 to 8 bytes cannot be split: they fit in one word and the next frame starts on a later word, so a
  split frame has at least 9 bytes; and a split frame under 64 bytes never has a third non-idle beat.
- `--directed` (channel 0; the other channels carry random good and short traffic): every short length
  n = 9..63 x every split m (8m < n) x every EOP offset r = 0..7 of a good frame ending right before it
  (back to back) or a word earlier, x a good frame starting right after it or a word later: 6,846
  scenarios (217 (n, m) pairs) per calendar.
- Mode `none`: the same streams with no short frame (the control: the bench and the engine agree there).
- `crc_short.py check`: for every frame of 64 bytes or more, at its EOP beat + 2 and on its D8 port
  (port 0 for the ending with the higher byte index, short frames counted as endings), out_valid,
  out_ch = its channel, out_crc = zlib.crc32(K) and out_err = (F != crc32(K)). It also counts results on
  the other port, results where no frame ended, and out_ch != in_ch 2 cycles before. Any of these fails
  the run. Checked against a 1-cycle shift of a passing output (every frame then fails).

Calendars IN-1, IN-8, IN-MIX and a random 8-slot calendar; seeds 1, 2, 3; 20,000 cycles each (directed:
until the sweep ends).

## Result: PASS, for both versions

| | Pilot A 79ec255 | Mint2 port fb86381 |
| --- | --- | --- |
| Good frames right (all runs) | 235,225 / 235,225 | 235,225 / 235,225 |
| of them in runs with short frames | 167,991 / 167,991 | 167,991 / 167,991 |
| Wrong, missing, other port, extra results, out_ch errors | 0 | 0 |
| Short frames (9-63 B, all 55 lengths), all over 2 non-idle beats | 89,158 | 89,158 |
| of them with idle beats of the channel between the pieces | 26,698 | 26,698 |
| of them ending in the same beat as a good frame | 32,174 | 32,174 |

Per run: `results/<tag>/summary.md`, `results/<tag>/rep/*.json`. No failing case, so there is no smallest
one to report.

Rerun: `bash beh/unit_crc_short/run.sh` (Pilot A) and `CRC_REPO=/home/chuck/eth_mac_crc_mint2
CRC_REV=fb86381 bash beh/unit_crc_short/run.sh mint2_fb86381`; about 10 minutes each.

Not tested (outside the request): short frames in one beat. With them a beat can end 3 or more frames,
more than the engine's 2 result ports (A4), so some result cannot be presented at all; the `any` mode
generates that traffic but is not in run.sh.
