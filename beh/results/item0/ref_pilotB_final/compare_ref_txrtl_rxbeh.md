# Part C (both RTL blocks) vs behavioral mac_top: boundary dump comparison

Reference beh/run/dump_rel_txrtl_rxbeh (behavioral regression, tag pilotB-step1-beh), new beh/run/dump_txrtl_rxbeh; beh/tools/compare_dumps.py --part C (classification rules in its header). Allowed kinds for this part: Part A's and Part B's kinds; in every part the ptx_port window (port pins with valid 0 in the first 16 cycles, see the header). Cov group reference: beh/run/dump_rel_txrtl_rxbeh.. Lean is the judge.

| Build | identical | allowed-only | differs | missing |
| --- | --- | --- | --- | --- |
| S16x2 | 120 | 121 | 0 | 0 |
| S8x4 | 124 | 113 | 0 | 0 |
| S4x6 | 123 | 114 | 0 | 0 |

Allowed kinds (runs):

- S16x2: run end: 121
- S4x6: run end: 114
- S8x4: run end: 113

| Build | Run | Verdict | Allowed | First difference (cycle, pin) | Cause chain |
| --- | --- | --- | --- | --- | --- |
| S16x2 | s1_card18SlotsClustered | allowed-only | run end (cycles 80 vs 79) | - | - |
| S16x2 | s1_card18SlotsInterleaved | allowed-only | run end (cycles 80 vs 79) | - | - |
| S16x2 | s1_card29Bp_thres0_R0 | allowed-only | run end (cycles 478 vs 477) | - | - |
| S16x2 | s1_card29Bp_thres0_R0Ref | allowed-only | run end (cycles 199 vs 198) | - | - |
| S16x2 | s1_card29Bp_thres0_R17 | allowed-only | run end (cycles 474 vs 473) | - | - |
| S16x2 | s1_card29Bp_thres0_R17Ref | allowed-only | run end (cycles 167 vs 166) | - | - |
| S16x2 | s1_card29Bp_thres4_R0 | allowed-only | run end (cycles 470 vs 469) | - | - |
| S16x2 | s1_card29Bp_thres4_R0Ref | allowed-only | run end (cycles 168 vs 167) | - | - |
| S16x2 | s1_card29Bp_thres4_R17 | allowed-only | run end (cycles 486 vs 485) | - | - |
| S16x2 | s1_card29Bp_thres4_R17Ref | allowed-only | run end (cycles 201 vs 200) | - | - |
| S16x2 | s1_card30Rx_PM1Next | allowed-only | run end (cycles 365 vs 364) | - | - |
| S16x2 | s1_card30Rx_PM1ViewNext | allowed-only | run end (cycles 221 vs 220) | - | - |
| S16x2 | s1_card30Rx_PM4cNext | allowed-only | run end (cycles 1341 vs 1340) | - | - |
| S16x2 | s1_card30Rx_PM4iNext | allowed-only | run end (cycles 1336 vs 1335) | - | - |
| S16x2 | s1_card30Rx_PM8Next | allowed-only | run end (cycles 2620 vs 2619) | - | - |
| S16x2 | s1_card30Rx_PMMIXNext | allowed-only | run end (cycles 2574 vs 2573) | - | - |
| S16x2 | s1_card31Txdesc_PM4i | allowed-only | run end (cycles 357 vs 356) | - | - |
| S16x2 | s1_card31Txdesc_PMMIX | allowed-only | run end (cycles 201 vs 200) | - | - |
| S16x2 | s1_card32Rx_PM1 | allowed-only | run end (cycles 398 vs 397) | - | - |
| S16x2 | s1_card32Rx_PM1View | allowed-only | run end (cycles 219 vs 218) | - | - |
| S16x2 | s1_card32Rx_PM4c | allowed-only | run end (cycles 1618 vs 1617) | - | - |
| S16x2 | s1_card32Rx_PM4i | allowed-only | run end (cycles 1456 vs 1455) | - | - |
| S16x2 | s1_card32Rx_PM8 | allowed-only | run end (cycles 3219 vs 3218) | - | - |
| S16x2 | s1_card32Rx_PMMIX | allowed-only | run end (cycles 2928 vs 2927) | - | - |
| S16x2 | s1_card33Wrap_PM8 | allowed-only | run end (cycles 396 vs 395) | - | - |
| S16x2 | s1_card33Wrap_PMMIX | allowed-only | run end (cycles 299 vs 298) | - | - |
| S16x2 | s1_card8AmGapsPm4 | allowed-only | run end (cycles 239 vs 238) | - | - |
| S16x2 | s1_rxCard14MinIpg | allowed-only | run end (cycles 69 vs 68) | - | - |
| S16x2 | s1_rxCard14MinIpg200G | identical | - | - | - |
| S16x2 | s1_rxCard14MinIpg400G | allowed-only | run end (cycles 127 vs 126) | - | - |
| S16x2 | s1_rxCard14MinIpg800G | allowed-only | run end (cycles 85 vs 84) | - | - |
| S16x2 | s1_rxInvalidCycles | allowed-only | run end (cycles 55 vs 54) | - | - |
| S16x2 | s1_rxInvalidCycles200G | identical | - | - | - |
| S16x2 | s1_rxInvalidCycles400G | allowed-only | run end (cycles 83 vs 82) | - | - |
| S16x2 | s1_rxInvalidCycles800G | allowed-only | run end (cycles 63 vs 62) | - | - |
| S16x2 | s1_rxInvalidCyclesRef | allowed-only | run end (cycles 55 vs 54) | - | - |
| S16x2 | s1_rxInvalidCyclesRef200G | identical | - | - | - |
| S16x2 | s1_rxInvalidCyclesRef400G | allowed-only | run end (cycles 67 vs 66) | - | - |
| S16x2 | s1_rxInvalidCyclesRef800G | allowed-only | run end (cycles 55 vs 54) | - | - |
| S16x2 | s1_txAmGaps | allowed-only | run end (cycles 65 vs 64) | - | - |
| S16x2 | s1_txAmGaps200G | identical | - | - | - |
| S16x2 | s1_txAmGaps400G | identical | - | - | - |
| S16x2 | s1_txAmGaps800G | allowed-only | run end (cycles 65 vs 64) | - | - |
| S16x2 | s1_txAmGapsRef | allowed-only | run end (cycles 65 vs 64) | - | - |
| S16x2 | s1_txAmGapsRef200G | identical | - | - | - |
| S16x2 | s1_txAmGapsRef400G | identical | - | - | - |
| S16x2 | s1_txAmGapsRef800G | allowed-only | run end (cycles 57 vs 56) | - | - |
| S16x2 | s1_txBackToBack | allowed-only | run end (cycles 59 vs 58) | - | - |
| S16x2 | s1_txBackToBack200G | identical | - | - | - |
| S16x2 | s1_txBackToBack400G | identical | - | - | - |
| S16x2 | s1_txBackToBack800G | allowed-only | run end (cycles 59 vs 58) | - | - |
| S16x2 | s1_txCard1 | allowed-only | run end (cycles 53 vs 52) | - | - |
| S16x2 | s1_txCard1200G | identical | - | - | - |
| S16x2 | s1_txCard1400G | identical | - | - | - |
| S16x2 | s1_txCard1800G | allowed-only | run end (cycles 49 vs 48) | - | - |
| S16x2 | s1_txCard2Pass | allowed-only | run end (cycles 59 vs 58) | - | - |
| S16x2 | s1_txCard2Pass200G | identical | - | - | - |
| S16x2 | s1_txCard2Pass400G | allowed-only | run end (cycles 51 vs 50) | - | - |
| S16x2 | s1_txCard2Pass800G | allowed-only | run end (cycles 51 vs 50) | - | - |
| S16x2 | s1_txCard3Corrupt | allowed-only | run end (cycles 53 vs 52) | - | - |
| S16x2 | s1_txCard3Corrupt200G | identical | - | - | - |
| S16x2 | s1_txCard3Corrupt400G | identical | - | - | - |
| S16x2 | s1_txCard3Corrupt800G | allowed-only | run end (cycles 49 vs 48) | - | - |
| S16x2 | s1_txCard4 | allowed-only | run end (cycles 59 vs 58) | - | - |
| S16x2 | s1_txCard4200G | identical | - | - | - |
| S16x2 | s1_txCard4400G | identical | - | - | - |
| S16x2 | s1_txCard4800G | allowed-only | run end (cycles 69 vs 68) | - | - |
| S16x2 | s1_txCard5Sizes | allowed-only | run end (cycles 60 vs 59) | - | - |
| S16x2 | s1_txCard5Sizes200G | identical | - | - | - |
| S16x2 | s1_txCard5Sizes400G | identical | - | - | - |
| S16x2 | s1_txCard5Sizes800G | allowed-only | run end (cycles 71 vs 70) | - | - |
| S16x2 | s1_txCard5_129B | allowed-only | run end (cycles 61 vs 60) | - | - |
| S16x2 | s1_txCard5_129B200G | identical | - | - | - |
| S16x2 | s1_txCard5_129B400G | identical | - | - | - |
| S16x2 | s1_txCard5_129B800G | allowed-only | run end (cycles 67 vs 66) | - | - |
| S16x2 | s1_txCard6TwoEnds | allowed-only | run end (cycles 55 vs 54) | - | - |
| S16x2 | s1_txCard6TwoEnds200G | identical | - | - | - |
| S16x2 | s1_txCard6TwoEnds400G | identical | - | - | - |
| S16x2 | s1_txCard6TwoEnds800G | allowed-only | run end (cycles 61 vs 60) | - | - |
| S16x2 | s1_txCard7 | allowed-only | run end (cycles 67 vs 66) | - | - |
| S16x2 | s1_txCard7200G | identical | - | - | - |
| S16x2 | s1_txCard7400G | identical | - | - | - |
| S16x2 | s1_txCard7800G | allowed-only | run end (cycles 85 vs 84) | - | - |
| S16x2 | rnd_mx1x16TInterleaved_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx1x16TInterleaved_s1_main | allowed-only | run end (cycles 238 vs 237) | - | - |
| S16x2 | rnd_mx1x16TInterleaved_s2_lb | identical | - | - | - |
| S16x2 | rnd_mx1x16TInterleaved_s2_main | allowed-only | run end (cycles 235 vs 234) | - | - |
| S16x2 | rnd_mx1x16TInterleaved_s3_lb | identical | - | - | - |
| S16x2 | rnd_mx1x16TInterleaved_s3_main | allowed-only | run end (cycles 251 vs 250) | - | - |
| S16x2 | rnd_mx1x200GSlot0_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx1x200GSlot0_s1_main | allowed-only | run end (cycles 231 vs 230) | - | - |
| S16x2 | rnd_mx1x200GSlot1_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx1x200GSlot1_s1_main | identical | - | - | - |
| S16x2 | rnd_mx1x200GSlot2_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx1x200GSlot2_s1_main | allowed-only | run end (cycles 289 vs 288) | - | - |
| S16x2 | rnd_mx1x200GSlot3_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx1x200GSlot3_s1_main | allowed-only | run end (cycles 306 vs 305) | - | - |
| S16x2 | rnd_mx1x200GSlot4_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx1x200GSlot4_s1_main | allowed-only | run end (cycles 267 vs 266) | - | - |
| S16x2 | rnd_mx1x200GSlot5_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx1x200GSlot5_s1_main | allowed-only | run end (cycles 356 vs 355) | - | - |
| S16x2 | rnd_mx1x200GSlot6_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx1x200GSlot6_s1_main | identical | - | - | - |
| S16x2 | rnd_mx1x200GSlot7_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx1x200GSlot7_s1_main | identical | - | - | - |
| S16x2 | rnd_mx1x400GClustered_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx1x400GClustered_s1_main | identical | - | - | - |
| S16x2 | rnd_mx1x400GInterleaved_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx1x400GInterleaved_s1_main | allowed-only | run end (cycles 335 vs 334) | - | - |
| S16x2 | rnd_mx1x400GRandom_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx1x400GRandom_s1_main | allowed-only | run end (cycles 246 vs 245) | - | - |
| S16x2 | rnd_mx1x800GClustered_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx1x800GClustered_s1_main | allowed-only | run end (cycles 298 vs 297) | - | - |
| S16x2 | rnd_mx1x800GInterleaved_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx1x800GInterleaved_s1_main | allowed-only | run end (cycles 253 vs 252) | - | - |
| S16x2 | rnd_mx1x800GRandom_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx1x800GRandom_s1_main | allowed-only | run end (cycles 280 vs 279) | - | - |
| S16x2 | rnd_mx2x200GClustered_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx2x200GClustered_s1_main | allowed-only | run end (cycles 296 vs 295) | - | - |
| S16x2 | rnd_mx2x200GInterleaved_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx2x200GInterleaved_s1_main | allowed-only | run end (cycles 327 vs 326) | - | - |
| S16x2 | rnd_mx2x200GRandom_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx2x200GRandom_s1_main | allowed-only | run end (cycles 281 vs 280) | - | - |
| S16x2 | rnd_mx2x400GClustered_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx2x400GClustered_s1_main | allowed-only | run end (cycles 274 vs 273) | - | - |
| S16x2 | rnd_mx2x400GInterleaved_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx2x400GInterleaved_s1_main | allowed-only | run end (cycles 301 vs 300) | - | - |
| S16x2 | rnd_mx2x400GRandom_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx2x400GRandom_s1_main | allowed-only | run end (cycles 259 vs 258) | - | - |
| S16x2 | rnd_mx2x800GClustered_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx2x800GClustered_s1_main | allowed-only | run end (cycles 319 vs 318) | - | - |
| S16x2 | rnd_mx2x800GInterleaved_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx2x800GInterleaved_s1_main | allowed-only | run end (cycles 223 vs 222) | - | - |
| S16x2 | rnd_mx2x800GRandom_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx2x800GRandom_s1_main | allowed-only | run end (cycles 284 vs 283) | - | - |
| S16x2 | rnd_mx3x200GClustered_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx3x200GClustered_s1_main | identical | - | - | - |
| S16x2 | rnd_mx3x200GInterleaved_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx3x200GInterleaved_s1_main | allowed-only | run end (cycles 313 vs 312) | - | - |
| S16x2 | rnd_mx3x200GRandom_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx3x200GRandom_s1_main | allowed-only | run end (cycles 290 vs 289) | - | - |
| S16x2 | rnd_mx3x400GClustered_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx3x400GClustered_s1_main | allowed-only | run end (cycles 295 vs 294) | - | - |
| S16x2 | rnd_mx3x400GInterleaved_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx3x400GInterleaved_s1_main | allowed-only | run end (cycles 337 vs 336) | - | - |
| S16x2 | rnd_mx3x400GRandom_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx3x400GRandom_s1_main | allowed-only | run end (cycles 265 vs 264) | - | - |
| S16x2 | rnd_mx4x200GClustered_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx4x200GClustered_s1_main | allowed-only | run end (cycles 241 vs 240) | - | - |
| S16x2 | rnd_mx4x200GInterleaved_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx4x200GInterleaved_s1_main | allowed-only | run end (cycles 357 vs 356) | - | - |
| S16x2 | rnd_mx4x200GRandom_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx4x200GRandom_s1_main | allowed-only | run end (cycles 360 vs 359) | - | - |
| S16x2 | rnd_mx4x400GClustered_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx4x400GClustered_s1_main | allowed-only | run end (cycles 335 vs 334) | - | - |
| S16x2 | rnd_mx4x400GClustered_s2_lb | identical | - | - | - |
| S16x2 | rnd_mx4x400GClustered_s2_main | allowed-only | run end (cycles 279 vs 278) | - | - |
| S16x2 | rnd_mx4x400GClustered_s3_lb | identical | - | - | - |
| S16x2 | rnd_mx4x400GClustered_s3_main | allowed-only | run end (cycles 289 vs 288) | - | - |
| S16x2 | rnd_mx4x400GInterleaved_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx4x400GInterleaved_s1_main | allowed-only | run end (cycles 329 vs 328) | - | - |
| S16x2 | rnd_mx4x400GInterleaved_s2_lb | identical | - | - | - |
| S16x2 | rnd_mx4x400GInterleaved_s2_main | allowed-only | run end (cycles 361 vs 360) | - | - |
| S16x2 | rnd_mx4x400GInterleaved_s3_lb | identical | - | - | - |
| S16x2 | rnd_mx4x400GInterleaved_s3_main | allowed-only | run end (cycles 345 vs 344) | - | - |
| S16x2 | rnd_mx4x400GRandom_s1_lb | identical | - | - | - |
| S16x2 | rnd_mx4x400GRandom_s1_main | allowed-only | run end (cycles 333 vs 332) | - | - |
| S16x2 | rnd_mxPm8Interleaved_s1_lb | identical | - | - | - |
| S16x2 | rnd_mxPm8Interleaved_s1_main | allowed-only | run end (cycles 305 vs 304) | - | - |
| S16x2 | rnd_mxPm8Interleaved_s2_lb | identical | - | - | - |
| S16x2 | rnd_mxPm8Interleaved_s2_main | allowed-only | run end (cycles 333 vs 332) | - | - |
| S16x2 | rnd_mxPm8Interleaved_s3_lb | identical | - | - | - |
| S16x2 | rnd_mxPm8Interleaved_s3_main | allowed-only | run end (cycles 344 vs 343) | - | - |
| S16x2 | rnd_mxPm8Random_s1_lb | identical | - | - | - |
| S16x2 | rnd_mxPm8Random_s1_main | allowed-only | run end (cycles 333 vs 332) | - | - |
| S16x2 | rnd_mxPm8Random_s2_lb | identical | - | - | - |
| S16x2 | rnd_mxPm8Random_s2_main | allowed-only | run end (cycles 331 vs 330) | - | - |
| S16x2 | rnd_mxPm8Random_s3_lb | identical | - | - | - |
| S16x2 | rnd_mxPm8Random_s3_main | allowed-only | run end (cycles 336 vs 335) | - | - |
| S16x2 | rnd_mxPmMix_s1_lb | identical | - | - | - |
| S16x2 | rnd_mxPmMix_s1_main | allowed-only | run end (cycles 330 vs 329) | - | - |
| S16x2 | rnd_mxPmMix_s2_lb | identical | - | - | - |
| S16x2 | rnd_mxPmMix_s2_main | allowed-only | run end (cycles 303 vs 302) | - | - |
| S16x2 | rnd_mxPmMix_s3_lb | identical | - | - | - |
| S16x2 | rnd_mxPmMix_s3_main | allowed-only | run end (cycles 336 vs 335) | - | - |
| S16x2 | rnd_mxRandomMix1_s1_lb | identical | - | - | - |
| S16x2 | rnd_mxRandomMix1_s1_main | allowed-only | run end (cycles 303 vs 302) | - | - |
| S16x2 | rnd_mxRandomMix2_s1_lb | identical | - | - | - |
| S16x2 | rnd_mxRandomMix2_s1_main | allowed-only | run end (cycles 319 vs 318) | - | - |
| S16x2 | rnd_mxRandomMix3_s1_lb | identical | - | - | - |
| S16x2 | rnd_mxRandomMix3_s1_main | allowed-only | run end (cycles 328 vs 327) | - | - |
| S16x2 | rnd_mxRandomMix4_s1_lb | identical | - | - | - |
| S16x2 | rnd_mxRandomMix4_s1_main | allowed-only | run end (cycles 356 vs 355) | - | - |
| S16x2 | sweep_PM1_129B | identical | - | - | - |
| S16x2 | sweep_PM1_1518B | identical | - | - | - |
| S16x2 | sweep_PM1_64B | identical | - | - | - |
| S16x2 | sweep_PM1_65B | identical | - | - | - |
| S16x2 | sweep_PM1_66B | identical | - | - | - |
| S16x2 | sweep_PM1_67B | identical | - | - | - |
| S16x2 | sweep_PM1_68B | identical | - | - | - |
| S16x2 | sweep_PM1_69B | identical | - | - | - |
| S16x2 | sweep_PM1_70B | identical | - | - | - |
| S16x2 | sweep_PM1_71B | identical | - | - | - |
| S16x2 | sweep_PM1_72B | identical | - | - | - |
| S16x2 | sweep_PM1_9216B | identical | - | - | - |
| S16x2 | sweep_PM4_129B | identical | - | - | - |
| S16x2 | sweep_PM4_1518B | identical | - | - | - |
| S16x2 | sweep_PM4_64B | identical | - | - | - |
| S16x2 | sweep_PM4_65B | identical | - | - | - |
| S16x2 | sweep_PM4_66B | identical | - | - | - |
| S16x2 | sweep_PM4_67B | identical | - | - | - |
| S16x2 | sweep_PM4_68B | identical | - | - | - |
| S16x2 | sweep_PM4_69B | identical | - | - | - |
| S16x2 | sweep_PM4_70B | identical | - | - | - |
| S16x2 | sweep_PM4_71B | identical | - | - | - |
| S16x2 | sweep_PM4_72B | identical | - | - | - |
| S16x2 | sweep_PM4_9216B | identical | - | - | - |
| S16x2 | sweep_PMMIX_129B | identical | - | - | - |
| S16x2 | sweep_PMMIX_1518B | identical | - | - | - |
| S16x2 | sweep_PMMIX_64B | identical | - | - | - |
| S16x2 | sweep_PMMIX_65B | identical | - | - | - |
| S16x2 | sweep_PMMIX_66B | identical | - | - | - |
| S16x2 | sweep_PMMIX_67B | identical | - | - | - |
| S16x2 | sweep_PMMIX_68B | identical | - | - | - |
| S16x2 | sweep_PMMIX_69B | identical | - | - | - |
| S16x2 | sweep_PMMIX_70B | identical | - | - | - |
| S16x2 | sweep_PMMIX_71B | identical | - | - | - |
| S16x2 | sweep_PMMIX_72B | identical | - | - | - |
| S16x2 | sweep_PMMIX_9216B | identical | - | - | - |
| S16x2 | cov_rx_eop_limit | allowed-only | run end (cycles 415 vs 414) | - | - |
| S16x2 | cov_rx_sop_limit | allowed-only | run end (cycles 163 vs 162) | - | - |
| S16x2 | cov_tx_fault_chain | allowed-only | run end (cycles 223 vs 222) | - | - |
| S16x2 | cov_tx_fault_pace | allowed-only | run end (cycles 222 vs 221) | - | - |
| S16x2 | cov_tx_stress_chain_s1 | allowed-only | run end (cycles 421 vs 420) | - | - |
| S16x2 | cov_tx_stress_chain_s2 | allowed-only | run end (cycles 329 vs 328) | - | - |
| S16x2 | cov_tx_stress_chain_s3 | allowed-only | run end (cycles 377 vs 376) | - | - |
| S16x2 | cov_tx_stress_pace_s1 | allowed-only | run end (cycles 286 vs 285) | - | - |
| S16x2 | cov_tx_stress_pace_s2 | allowed-only | run end (cycles 262 vs 261) | - | - |
| S16x2 | cov_tx_stress_pace_s3 | allowed-only | run end (cycles 408 vs 407) | - | - |
| S16x2 | pwr_rnd_mx4x200GInterleaved_s1_main | allowed-only | run end (cycles 357 vs 356) | - | - |
| S16x2 | rst_rnd_mx4x200GInterleaved_s1_main | allowed-only | run end (cycles 449 vs 448) | - | - |
| S8x4 | s1_card18SlotsClustered_S8x4 | allowed-only | run end (cycles 80 vs 79) | - | - |
| S8x4 | s1_card18SlotsInterleaved_S8x4 | allowed-only | run end (cycles 80 vs 79) | - | - |
| S8x4 | s1_card29Bp_thres0_R0Ref_S8x4 | allowed-only | run end (cycles 169 vs 168) | - | - |
| S8x4 | s1_card29Bp_thres0_R0_S8x4 | allowed-only | run end (cycles 470 vs 469) | - | - |
| S8x4 | s1_card29Bp_thres0_R17Ref_S8x4 | allowed-only | run end (cycles 179 vs 178) | - | - |
| S8x4 | s1_card29Bp_thres0_R17_S8x4 | allowed-only | run end (cycles 474 vs 473) | - | - |
| S8x4 | s1_card29Bp_thres4_R0Ref_S8x4 | allowed-only | run end (cycles 195 vs 194) | - | - |
| S8x4 | s1_card29Bp_thres4_R0_S8x4 | allowed-only | run end (cycles 474 vs 473) | - | - |
| S8x4 | s1_card29Bp_thres4_R17Ref_S8x4 | allowed-only | run end (cycles 209 vs 208) | - | - |
| S8x4 | s1_card29Bp_thres4_R17_S8x4 | allowed-only | run end (cycles 494 vs 493) | - | - |
| S8x4 | s1_card30Rx_PM1Next_S8x4 | allowed-only | run end (cycles 339 vs 338) | - | - |
| S8x4 | s1_card30Rx_PM4cNext_S8x4 | allowed-only | run end (cycles 1240 vs 1239) | - | - |
| S8x4 | s1_card30Rx_PM4iNext_S8x4 | allowed-only | run end (cycles 1241 vs 1240) | - | - |
| S8x4 | s1_card30Rx_PM8Next_S8x4 | allowed-only | run end (cycles 2449 vs 2448) | - | - |
| S8x4 | s1_card30Rx_PMMIXNext_S8x4 | allowed-only | run end (cycles 2420 vs 2419) | - | - |
| S8x4 | s1_card31Txdesc_PM4i_S8x4 | allowed-only | run end (cycles 313 vs 312) | - | - |
| S8x4 | s1_card31Txdesc_PMMIX_S8x4 | allowed-only | run end (cycles 180 vs 179) | - | - |
| S8x4 | s1_card32Rx_PM1_S8x4 | allowed-only | run end (cycles 434 vs 433) | - | - |
| S8x4 | s1_card32Rx_PM4c_S8x4 | allowed-only | run end (cycles 1658 vs 1657) | - | - |
| S8x4 | s1_card32Rx_PM4i_S8x4 | allowed-only | run end (cycles 1660 vs 1659) | - | - |
| S8x4 | s1_card32Rx_PM8_S8x4 | allowed-only | run end (cycles 3520 vs 3519) | - | - |
| S8x4 | s1_card32Rx_PMMIX_S8x4 | allowed-only | run end (cycles 3032 vs 3031) | - | - |
| S8x4 | s1_card33Wrap_PM8_S8x4 | allowed-only | run end (cycles 368 vs 367) | - | - |
| S8x4 | s1_card33Wrap_PMMIX_S8x4 | allowed-only | run end (cycles 355 vs 354) | - | - |
| S8x4 | s1_card8AmGapsPm4Ref_S8x4 | allowed-only | run end (cycles 239 vs 238) | - | - |
| S8x4 | s1_rxCard14MinIpg200G_S8x4 | identical | - | - | - |
| S8x4 | s1_rxCard14MinIpg400G_S8x4 | allowed-only | run end (cycles 127 vs 126) | - | - |
| S8x4 | s1_rxCard14MinIpg800G_S8x4 | allowed-only | run end (cycles 85 vs 84) | - | - |
| S8x4 | s1_rxCard14MinIpg_S8x4 | allowed-only | run end (cycles 65 vs 64) | - | - |
| S8x4 | s1_rxInvalidCycles200G_S8x4 | identical | - | - | - |
| S8x4 | s1_rxInvalidCycles400G_S8x4 | allowed-only | run end (cycles 83 vs 82) | - | - |
| S8x4 | s1_rxInvalidCycles800G_S8x4 | allowed-only | run end (cycles 63 vs 62) | - | - |
| S8x4 | s1_rxInvalidCyclesRef200G_S8x4 | identical | - | - | - |
| S8x4 | s1_rxInvalidCyclesRef400G_S8x4 | allowed-only | run end (cycles 67 vs 66) | - | - |
| S8x4 | s1_rxInvalidCyclesRef800G_S8x4 | allowed-only | run end (cycles 55 vs 54) | - | - |
| S8x4 | s1_rxInvalidCyclesRef_S8x4 | allowed-only | run end (cycles 50 vs 49) | - | - |
| S8x4 | s1_rxInvalidCycles_S8x4 | allowed-only | run end (cycles 54 vs 53) | - | - |
| S8x4 | s1_txAmGaps200G_S8x4 | identical | - | - | - |
| S8x4 | s1_txAmGaps400G_S8x4 | identical | - | - | - |
| S8x4 | s1_txAmGaps800G_S8x4 | allowed-only | run end (cycles 65 vs 64) | - | - |
| S8x4 | s1_txAmGapsRef200G_S8x4 | identical | - | - | - |
| S8x4 | s1_txAmGapsRef400G_S8x4 | identical | - | - | - |
| S8x4 | s1_txAmGapsRef800G_S8x4 | allowed-only | run end (cycles 57 vs 56) | - | - |
| S8x4 | s1_txAmGapsRef_S8x4 | allowed-only | run end (cycles 53 vs 52) | - | - |
| S8x4 | s1_txAmGaps_S8x4 | allowed-only | run end (cycles 57 vs 56) | - | - |
| S8x4 | s1_txBackToBack200G_S8x4 | identical | - | - | - |
| S8x4 | s1_txBackToBack400G_S8x4 | identical | - | - | - |
| S8x4 | s1_txBackToBack800G_S8x4 | allowed-only | run end (cycles 59 vs 58) | - | - |
| S8x4 | s1_txBackToBack_S8x4 | allowed-only | run end (cycles 54 vs 53) | - | - |
| S8x4 | s1_txCard1200G_S8x4 | identical | - | - | - |
| S8x4 | s1_txCard1400G_S8x4 | identical | - | - | - |
| S8x4 | s1_txCard1800G_S8x4 | allowed-only | run end (cycles 49 vs 48) | - | - |
| S8x4 | s1_txCard1_S8x4 | allowed-only | run end (cycles 49 vs 48) | - | - |
| S8x4 | s1_txCard2Pass200G_S8x4 | identical | - | - | - |
| S8x4 | s1_txCard2Pass400G_S8x4 | allowed-only | run end (cycles 51 vs 50) | - | - |
| S8x4 | s1_txCard2Pass800G_S8x4 | allowed-only | run end (cycles 51 vs 50) | - | - |
| S8x4 | s1_txCard2Pass_S8x4 | allowed-only | run end (cycles 52 vs 51) | - | - |
| S8x4 | s1_txCard3Corrupt200G_S8x4 | identical | - | - | - |
| S8x4 | s1_txCard3Corrupt400G_S8x4 | identical | - | - | - |
| S8x4 | s1_txCard3Corrupt800G_S8x4 | allowed-only | run end (cycles 49 vs 48) | - | - |
| S8x4 | s1_txCard3Corrupt_S8x4 | allowed-only | run end (cycles 49 vs 48) | - | - |
| S8x4 | s1_txCard4200G_S8x4 | identical | - | - | - |
| S8x4 | s1_txCard4400G_S8x4 | identical | - | - | - |
| S8x4 | s1_txCard4800G_S8x4 | allowed-only | run end (cycles 69 vs 68) | - | - |
| S8x4 | s1_txCard4_S8x4 | allowed-only | run end (cycles 59 vs 58) | - | - |
| S8x4 | s1_txCard5Sizes200G_S8x4 | identical | - | - | - |
| S8x4 | s1_txCard5Sizes400G_S8x4 | identical | - | - | - |
| S8x4 | s1_txCard5Sizes800G_S8x4 | allowed-only | run end (cycles 67 vs 66) | - | - |
| S8x4 | s1_txCard5Sizes_S8x4 | allowed-only | run end (cycles 58 vs 57) | - | - |
| S8x4 | s1_txCard5_129B200G_S8x4 | identical | - | - | - |
| S8x4 | s1_txCard5_129B400G_S8x4 | identical | - | - | - |
| S8x4 | s1_txCard5_129B800G_S8x4 | allowed-only | run end (cycles 67 vs 66) | - | - |
| S8x4 | s1_txCard5_129B_S8x4 | allowed-only | run end (cycles 58 vs 57) | - | - |
| S8x4 | s1_txCard6TwoEnds200G_S8x4 | identical | - | - | - |
| S8x4 | s1_txCard6TwoEnds400G_S8x4 | identical | - | - | - |
| S8x4 | s1_txCard6TwoEnds800G_S8x4 | allowed-only | run end (cycles 61 vs 60) | - | - |
| S8x4 | s1_txCard6TwoEnds_S8x4 | allowed-only | run end (cycles 55 vs 54) | - | - |
| S8x4 | s1_txCard7200G_S8x4 | identical | - | - | - |
| S8x4 | s1_txCard7400G_S8x4 | identical | - | - | - |
| S8x4 | s1_txCard7800G_S8x4 | allowed-only | run end (cycles 85 vs 84) | - | - |
| S8x4 | s1_txCard7_S8x4 | allowed-only | run end (cycles 67 vs 66) | - | - |
| S8x4 | rnd_mx1x16TInterleaved_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x16TInterleaved_s1_main_S8x4 | allowed-only | run end (cycles 215 vs 214) | - | - |
| S8x4 | rnd_mx1x16TInterleaved_s2_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x16TInterleaved_s2_main_S8x4 | allowed-only | run end (cycles 289 vs 288) | - | - |
| S8x4 | rnd_mx1x16TInterleaved_s3_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x16TInterleaved_s3_main_S8x4 | allowed-only | run end (cycles 235 vs 234) | - | - |
| S8x4 | rnd_mx1x200GSlot0_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x200GSlot0_s1_main_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x200GSlot1_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x200GSlot1_s1_main_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x200GSlot2_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x200GSlot2_s1_main_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x200GSlot3_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x200GSlot3_s1_main_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x200GSlot4_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x200GSlot4_s1_main_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x200GSlot5_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x200GSlot5_s1_main_S8x4 | allowed-only | run end (cycles 244 vs 243) | - | - |
| S8x4 | rnd_mx1x200GSlot6_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x200GSlot6_s1_main_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x200GSlot7_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x200GSlot7_s1_main_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x400GClustered_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x400GClustered_s1_main_S8x4 | allowed-only | run end (cycles 264 vs 263) | - | - |
| S8x4 | rnd_mx1x400GInterleaved_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x400GInterleaved_s1_main_S8x4 | allowed-only | run end (cycles 211 vs 210) | - | - |
| S8x4 | rnd_mx1x400GRandom_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x400GRandom_s1_main_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x800GClustered_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x800GClustered_s1_main_S8x4 | allowed-only | run end (cycles 264 vs 263) | - | - |
| S8x4 | rnd_mx1x800GInterleaved_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x800GInterleaved_s1_main_S8x4 | allowed-only | run end (cycles 253 vs 252) | - | - |
| S8x4 | rnd_mx1x800GRandom_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx1x800GRandom_s1_main_S8x4 | allowed-only | run end (cycles 237 vs 236) | - | - |
| S8x4 | rnd_mx2x200GClustered_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx2x200GClustered_s1_main_S8x4 | allowed-only | run end (cycles 360 vs 359) | - | - |
| S8x4 | rnd_mx2x200GInterleaved_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx2x200GInterleaved_s1_main_S8x4 | allowed-only | run end (cycles 351 vs 350) | - | - |
| S8x4 | rnd_mx2x200GRandom_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx2x200GRandom_s1_main_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx2x400GClustered_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx2x400GClustered_s1_main_S8x4 | allowed-only | run end (cycles 274 vs 273) | - | - |
| S8x4 | rnd_mx2x400GInterleaved_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx2x400GInterleaved_s1_main_S8x4 | allowed-only | run end (cycles 257 vs 256) | - | - |
| S8x4 | rnd_mx2x400GRandom_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx2x400GRandom_s1_main_S8x4 | allowed-only | run end (cycles 249 vs 248) | - | - |
| S8x4 | rnd_mx2x800GClustered_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx2x800GClustered_s1_main_S8x4 | allowed-only | run end (cycles 366 vs 365) | - | - |
| S8x4 | rnd_mx2x800GInterleaved_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx2x800GInterleaved_s1_main_S8x4 | allowed-only | run end (cycles 320 vs 319) | - | - |
| S8x4 | rnd_mx2x800GRandom_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx2x800GRandom_s1_main_S8x4 | allowed-only | run end (cycles 255 vs 254) | - | - |
| S8x4 | rnd_mx3x200GClustered_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx3x200GClustered_s1_main_S8x4 | allowed-only | run end (cycles 313 vs 312) | - | - |
| S8x4 | rnd_mx3x200GInterleaved_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx3x200GInterleaved_s1_main_S8x4 | allowed-only | run end (cycles 281 vs 280) | - | - |
| S8x4 | rnd_mx3x200GRandom_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx3x200GRandom_s1_main_S8x4 | allowed-only | run end (cycles 300 vs 299) | - | - |
| S8x4 | rnd_mx3x400GClustered_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx3x400GClustered_s1_main_S8x4 | allowed-only | run end (cycles 265 vs 264) | - | - |
| S8x4 | rnd_mx3x400GInterleaved_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx3x400GInterleaved_s1_main_S8x4 | allowed-only | run end (cycles 279 vs 278) | - | - |
| S8x4 | rnd_mx3x400GRandom_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx3x400GRandom_s1_main_S8x4 | allowed-only | run end (cycles 334 vs 333) | - | - |
| S8x4 | rnd_mx4x200GClustered_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx4x200GClustered_s1_main_S8x4 | allowed-only | run end (cycles 311 vs 310) | - | - |
| S8x4 | rnd_mx4x200GInterleaved_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx4x200GInterleaved_s1_main_S8x4 | allowed-only | run end (cycles 331 vs 330) | - | - |
| S8x4 | rnd_mx4x200GRandom_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx4x200GRandom_s1_main_S8x4 | allowed-only | run end (cycles 329 vs 328) | - | - |
| S8x4 | rnd_mx4x400GClustered_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx4x400GClustered_s1_main_S8x4 | allowed-only | run end (cycles 309 vs 308) | - | - |
| S8x4 | rnd_mx4x400GClustered_s2_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx4x400GClustered_s2_main_S8x4 | allowed-only | run end (cycles 321 vs 320) | - | - |
| S8x4 | rnd_mx4x400GClustered_s3_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx4x400GClustered_s3_main_S8x4 | allowed-only | run end (cycles 288 vs 287) | - | - |
| S8x4 | rnd_mx4x400GInterleaved_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx4x400GInterleaved_s1_main_S8x4 | allowed-only | run end (cycles 310 vs 309) | - | - |
| S8x4 | rnd_mx4x400GInterleaved_s2_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx4x400GInterleaved_s2_main_S8x4 | allowed-only | run end (cycles 323 vs 322) | - | - |
| S8x4 | rnd_mx4x400GInterleaved_s3_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx4x400GInterleaved_s3_main_S8x4 | allowed-only | run end (cycles 350 vs 349) | - | - |
| S8x4 | rnd_mx4x400GRandom_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mx4x400GRandom_s1_main_S8x4 | allowed-only | run end (cycles 320 vs 319) | - | - |
| S8x4 | rnd_mxPm8Interleaved_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mxPm8Interleaved_s1_main_S8x4 | allowed-only | run end (cycles 346 vs 345) | - | - |
| S8x4 | rnd_mxPm8Interleaved_s2_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mxPm8Interleaved_s2_main_S8x4 | allowed-only | run end (cycles 339 vs 338) | - | - |
| S8x4 | rnd_mxPm8Interleaved_s3_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mxPm8Interleaved_s3_main_S8x4 | allowed-only | run end (cycles 326 vs 325) | - | - |
| S8x4 | rnd_mxPm8Random_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mxPm8Random_s1_main_S8x4 | allowed-only | run end (cycles 365 vs 364) | - | - |
| S8x4 | rnd_mxPm8Random_s2_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mxPm8Random_s2_main_S8x4 | allowed-only | run end (cycles 354 vs 353) | - | - |
| S8x4 | rnd_mxPm8Random_s3_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mxPm8Random_s3_main_S8x4 | allowed-only | run end (cycles 334 vs 333) | - | - |
| S8x4 | rnd_mxPmMix_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mxPmMix_s1_main_S8x4 | allowed-only | run end (cycles 325 vs 324) | - | - |
| S8x4 | rnd_mxPmMix_s2_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mxPmMix_s2_main_S8x4 | allowed-only | run end (cycles 271 vs 270) | - | - |
| S8x4 | rnd_mxPmMix_s3_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mxPmMix_s3_main_S8x4 | allowed-only | run end (cycles 354 vs 353) | - | - |
| S8x4 | rnd_mxRandomMix1_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mxRandomMix1_s1_main_S8x4 | allowed-only | run end (cycles 351 vs 350) | - | - |
| S8x4 | rnd_mxRandomMix2_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mxRandomMix2_s1_main_S8x4 | allowed-only | run end (cycles 360 vs 359) | - | - |
| S8x4 | rnd_mxRandomMix3_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mxRandomMix3_s1_main_S8x4 | allowed-only | run end (cycles 279 vs 278) | - | - |
| S8x4 | rnd_mxRandomMix4_s1_lb_S8x4 | identical | - | - | - |
| S8x4 | rnd_mxRandomMix4_s1_main_S8x4 | allowed-only | run end (cycles 335 vs 334) | - | - |
| S8x4 | sweep_PM1_129B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM1_1518B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM1_64B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM1_65B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM1_66B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM1_67B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM1_68B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM1_69B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM1_70B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM1_71B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM1_72B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM1_9216B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM4_129B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM4_1518B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM4_64B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM4_65B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM4_66B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM4_67B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM4_68B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM4_69B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM4_70B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM4_71B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM4_72B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PM4_9216B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PMMIX_129B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PMMIX_1518B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PMMIX_64B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PMMIX_65B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PMMIX_66B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PMMIX_67B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PMMIX_68B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PMMIX_69B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PMMIX_70B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PMMIX_71B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PMMIX_72B_S8x4 | identical | - | - | - |
| S8x4 | sweep_PMMIX_9216B_S8x4 | identical | - | - | - |
| S8x4 | cov_tx_fault_chain_S8x4 | allowed-only | run end (cycles 223 vs 222) | - | - |
| S8x4 | cov_tx_fault_pace_S8x4 | allowed-only | run end (cycles 222 vs 221) | - | - |
| S8x4 | cov_tx_stress_chain_s1_S8x4 | allowed-only | run end (cycles 371 vs 370) | - | - |
| S8x4 | cov_tx_stress_chain_s2_S8x4 | allowed-only | run end (cycles 134 vs 133) | - | - |
| S8x4 | cov_tx_stress_chain_s3_S8x4 | allowed-only | run end (cycles 344 vs 343) | - | - |
| S8x4 | cov_tx_stress_pace_s1_S8x4 | allowed-only | run end (cycles 243 vs 242) | - | - |
| S8x4 | cov_tx_stress_pace_s2_S8x4 | allowed-only | run end (cycles 244 vs 243) | - | - |
| S8x4 | cov_tx_stress_pace_s3_S8x4 | allowed-only | run end (cycles 268 vs 267) | - | - |
| S8x4 | pwr_rnd_mx4x200GInterleaved_s1_main_S8x4 | allowed-only | run end (cycles 331 vs 330) | - | - |
| S8x4 | rst_rnd_mx4x200GInterleaved_s1_main_S8x4 | allowed-only | run end (cycles 423 vs 422) | - | - |
| S4x6 | s1_card18SlotsClustered_S4x6 | allowed-only | run end (cycles 80 vs 79) | - | - |
| S4x6 | s1_card18SlotsInterleaved_S4x6 | allowed-only | run end (cycles 80 vs 79) | - | - |
| S4x6 | s1_card29Bp_thres0_R0Ref_S4x6 | allowed-only | run end (cycles 203 vs 202) | - | - |
| S4x6 | s1_card29Bp_thres0_R0_S4x6 | allowed-only | run end (cycles 486 vs 485) | - | - |
| S4x6 | s1_card29Bp_thres0_R13Ref_S4x6 | allowed-only | run end (cycles 209 vs 208) | - | - |
| S4x6 | s1_card29Bp_thres0_R13_S4x6 | allowed-only | run end (cycles 482 vs 481) | - | - |
| S4x6 | s1_card29Bp_thres4_R0Ref_S4x6 | allowed-only | run end (cycles 212 vs 211) | - | - |
| S4x6 | s1_card29Bp_thres4_R0_S4x6 | allowed-only | run end (cycles 490 vs 489) | - | - |
| S4x6 | s1_card29Bp_thres4_R13Ref_S4x6 | allowed-only | run end (cycles 204 vs 203) | - | - |
| S4x6 | s1_card29Bp_thres4_R13_S4x6 | allowed-only | run end (cycles 490 vs 489) | - | - |
| S4x6 | s1_card30Rx_PM1Next_S4x6 | allowed-only | run end (cycles 319 vs 318) | - | - |
| S4x6 | s1_card30Rx_PM4cNext_S4x6 | allowed-only | run end (cycles 1164 vs 1163) | - | - |
| S4x6 | s1_card30Rx_PM4iNext_S4x6 | allowed-only | run end (cycles 1168 vs 1167) | - | - |
| S4x6 | s1_card30Rx_PM8Next_S4x6 | allowed-only | run end (cycles 2284 vs 2283) | - | - |
| S4x6 | s1_card30Rx_PMMIXNext_S4x6 | allowed-only | run end (cycles 2198 vs 2197) | - | - |
| S4x6 | s1_card31Txdesc_PM4i_S4x6 | allowed-only | run end (cycles 333 vs 332) | - | - |
| S4x6 | s1_card31Txdesc_PMMIX_S4x6 | allowed-only | run end (cycles 219 vs 218) | - | - |
| S4x6 | s1_card32Rx_PM1_S4x6 | allowed-only | run end (cycles 443 vs 442) | - | - |
| S4x6 | s1_card32Rx_PM4c_S4x6 | allowed-only | run end (cycles 1738 vs 1737) | - | - |
| S4x6 | s1_card32Rx_PM4i_S4x6 | allowed-only | run end (cycles 1615 vs 1614) | - | - |
| S4x6 | s1_card32Rx_PM8_S4x6 | allowed-only | run end (cycles 3461 vs 3460) | - | - |
| S4x6 | s1_card32Rx_PMMIX_S4x6 | allowed-only | run end (cycles 3598 vs 3597) | - | - |
| S4x6 | s1_card33Wrap_PM8_S4x6 | allowed-only | run end (cycles 444 vs 443) | - | - |
| S4x6 | s1_card33Wrap_PMMIX_S4x6 | allowed-only | run end (cycles 331 vs 330) | - | - |
| S4x6 | s1_card8AmGapsPm4Ref_S4x6 | allowed-only | run end (cycles 236 vs 235) | - | - |
| S4x6 | s1_rxCard14MinIpg200G_S4x6 | identical | - | - | - |
| S4x6 | s1_rxCard14MinIpg400G_S4x6 | allowed-only | run end (cycles 127 vs 126) | - | - |
| S4x6 | s1_rxCard14MinIpg800G_S4x6 | allowed-only | run end (cycles 85 vs 84) | - | - |
| S4x6 | s1_rxCard14MinIpg_S4x6 | allowed-only | run end (cycles 65 vs 64) | - | - |
| S4x6 | s1_rxInvalidCycles200G_S4x6 | identical | - | - | - |
| S4x6 | s1_rxInvalidCycles400G_S4x6 | allowed-only | run end (cycles 83 vs 82) | - | - |
| S4x6 | s1_rxInvalidCycles800G_S4x6 | allowed-only | run end (cycles 63 vs 62) | - | - |
| S4x6 | s1_rxInvalidCyclesRef200G_S4x6 | identical | - | - | - |
| S4x6 | s1_rxInvalidCyclesRef400G_S4x6 | allowed-only | run end (cycles 67 vs 66) | - | - |
| S4x6 | s1_rxInvalidCyclesRef800G_S4x6 | allowed-only | run end (cycles 55 vs 54) | - | - |
| S4x6 | s1_rxInvalidCyclesRef_S4x6 | allowed-only | run end (cycles 50 vs 49) | - | - |
| S4x6 | s1_rxInvalidCycles_S4x6 | allowed-only | run end (cycles 54 vs 53) | - | - |
| S4x6 | s1_txAmGaps200G_S4x6 | identical | - | - | - |
| S4x6 | s1_txAmGaps400G_S4x6 | identical | - | - | - |
| S4x6 | s1_txAmGaps800G_S4x6 | allowed-only | run end (cycles 65 vs 64) | - | - |
| S4x6 | s1_txAmGapsRef200G_S4x6 | identical | - | - | - |
| S4x6 | s1_txAmGapsRef400G_S4x6 | identical | - | - | - |
| S4x6 | s1_txAmGapsRef800G_S4x6 | allowed-only | run end (cycles 57 vs 56) | - | - |
| S4x6 | s1_txAmGapsRef_S4x6 | allowed-only | run end (cycles 53 vs 52) | - | - |
| S4x6 | s1_txAmGaps_S4x6 | allowed-only | run end (cycles 57 vs 56) | - | - |
| S4x6 | s1_txBackToBack200G_S4x6 | identical | - | - | - |
| S4x6 | s1_txBackToBack400G_S4x6 | identical | - | - | - |
| S4x6 | s1_txBackToBack800G_S4x6 | allowed-only | run end (cycles 59 vs 58) | - | - |
| S4x6 | s1_txBackToBack_S4x6 | allowed-only | run end (cycles 54 vs 53) | - | - |
| S4x6 | s1_txCard1200G_S4x6 | identical | - | - | - |
| S4x6 | s1_txCard1400G_S4x6 | identical | - | - | - |
| S4x6 | s1_txCard1800G_S4x6 | allowed-only | run end (cycles 49 vs 48) | - | - |
| S4x6 | s1_txCard1_S4x6 | allowed-only | run end (cycles 49 vs 48) | - | - |
| S4x6 | s1_txCard2Pass200G_S4x6 | identical | - | - | - |
| S4x6 | s1_txCard2Pass400G_S4x6 | allowed-only | run end (cycles 51 vs 50) | - | - |
| S4x6 | s1_txCard2Pass800G_S4x6 | allowed-only | run end (cycles 51 vs 50) | - | - |
| S4x6 | s1_txCard2Pass_S4x6 | allowed-only | run end (cycles 52 vs 51) | - | - |
| S4x6 | s1_txCard3Corrupt200G_S4x6 | identical | - | - | - |
| S4x6 | s1_txCard3Corrupt400G_S4x6 | identical | - | - | - |
| S4x6 | s1_txCard3Corrupt800G_S4x6 | allowed-only | run end (cycles 49 vs 48) | - | - |
| S4x6 | s1_txCard3Corrupt_S4x6 | allowed-only | run end (cycles 49 vs 48) | - | - |
| S4x6 | s1_txCard4200G_S4x6 | identical | - | - | - |
| S4x6 | s1_txCard4400G_S4x6 | identical | - | - | - |
| S4x6 | s1_txCard4800G_S4x6 | allowed-only | run end (cycles 69 vs 68) | - | - |
| S4x6 | s1_txCard4_S4x6 | allowed-only | run end (cycles 59 vs 58) | - | - |
| S4x6 | s1_txCard5Sizes200G_S4x6 | identical | - | - | - |
| S4x6 | s1_txCard5Sizes400G_S4x6 | identical | - | - | - |
| S4x6 | s1_txCard5Sizes800G_S4x6 | allowed-only | run end (cycles 63 vs 62) | - | - |
| S4x6 | s1_txCard5Sizes_S4x6 | allowed-only | run end (cycles 56 vs 55) | - | - |
| S4x6 | s1_txCard5_129B200G_S4x6 | identical | - | - | - |
| S4x6 | s1_txCard5_129B400G_S4x6 | identical | - | - | - |
| S4x6 | s1_txCard5_129B800G_S4x6 | allowed-only | run end (cycles 67 vs 66) | - | - |
| S4x6 | s1_txCard5_129B_S4x6 | allowed-only | run end (cycles 58 vs 57) | - | - |
| S4x6 | s1_txCard6TwoEnds200G_S4x6 | identical | - | - | - |
| S4x6 | s1_txCard6TwoEnds400G_S4x6 | identical | - | - | - |
| S4x6 | s1_txCard6TwoEnds800G_S4x6 | allowed-only | run end (cycles 59 vs 58) | - | - |
| S4x6 | s1_txCard6TwoEnds_S4x6 | allowed-only | run end (cycles 54 vs 53) | - | - |
| S4x6 | s1_txCard7200G_S4x6 | identical | - | - | - |
| S4x6 | s1_txCard7400G_S4x6 | identical | - | - | - |
| S4x6 | s1_txCard7800G_S4x6 | allowed-only | run end (cycles 77 vs 76) | - | - |
| S4x6 | s1_txCard7_S4x6 | allowed-only | run end (cycles 63 vs 62) | - | - |
| S4x6 | rnd_mx1x16TInterleaved_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x16TInterleaved_s1_main_S4x6 | allowed-only | run end (cycles 280 vs 279) | - | - |
| S4x6 | rnd_mx1x16TInterleaved_s2_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x16TInterleaved_s2_main_S4x6 | allowed-only | run end (cycles 230 vs 229) | - | - |
| S4x6 | rnd_mx1x16TInterleaved_s3_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x16TInterleaved_s3_main_S4x6 | allowed-only | run end (cycles 240 vs 239) | - | - |
| S4x6 | rnd_mx1x200GSlot0_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x200GSlot0_s1_main_S4x6 | allowed-only | run end (cycles 239 vs 238) | - | - |
| S4x6 | rnd_mx1x200GSlot1_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x200GSlot1_s1_main_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x200GSlot2_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x200GSlot2_s1_main_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x200GSlot3_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x200GSlot3_s1_main_S4x6 | allowed-only | run end (cycles 290 vs 289) | - | - |
| S4x6 | rnd_mx1x200GSlot4_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x200GSlot4_s1_main_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x200GSlot5_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x200GSlot5_s1_main_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x200GSlot6_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x200GSlot6_s1_main_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x200GSlot7_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x200GSlot7_s1_main_S4x6 | allowed-only | run end (cycles 230 vs 229) | - | - |
| S4x6 | rnd_mx1x400GClustered_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x400GClustered_s1_main_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x400GInterleaved_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x400GInterleaved_s1_main_S4x6 | allowed-only | run end (cycles 283 vs 282) | - | - |
| S4x6 | rnd_mx1x400GRandom_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x400GRandom_s1_main_S4x6 | allowed-only | run end (cycles 264 vs 263) | - | - |
| S4x6 | rnd_mx1x800GClustered_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x800GClustered_s1_main_S4x6 | allowed-only | run end (cycles 242 vs 241) | - | - |
| S4x6 | rnd_mx1x800GInterleaved_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x800GInterleaved_s1_main_S4x6 | allowed-only | run end (cycles 233 vs 232) | - | - |
| S4x6 | rnd_mx1x800GRandom_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx1x800GRandom_s1_main_S4x6 | allowed-only | run end (cycles 288 vs 287) | - | - |
| S4x6 | rnd_mx2x200GClustered_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx2x200GClustered_s1_main_S4x6 | allowed-only | run end (cycles 264 vs 263) | - | - |
| S4x6 | rnd_mx2x200GInterleaved_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx2x200GInterleaved_s1_main_S4x6 | allowed-only | run end (cycles 283 vs 282) | - | - |
| S4x6 | rnd_mx2x200GRandom_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx2x200GRandom_s1_main_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx2x400GClustered_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx2x400GClustered_s1_main_S4x6 | allowed-only | run end (cycles 298 vs 297) | - | - |
| S4x6 | rnd_mx2x400GInterleaved_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx2x400GInterleaved_s1_main_S4x6 | allowed-only | run end (cycles 283 vs 282) | - | - |
| S4x6 | rnd_mx2x400GRandom_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx2x400GRandom_s1_main_S4x6 | allowed-only | run end (cycles 279 vs 278) | - | - |
| S4x6 | rnd_mx2x800GClustered_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx2x800GClustered_s1_main_S4x6 | allowed-only | run end (cycles 230 vs 229) | - | - |
| S4x6 | rnd_mx2x800GInterleaved_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx2x800GInterleaved_s1_main_S4x6 | allowed-only | run end (cycles 251 vs 250) | - | - |
| S4x6 | rnd_mx2x800GRandom_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx2x800GRandom_s1_main_S4x6 | allowed-only | run end (cycles 284 vs 283) | - | - |
| S4x6 | rnd_mx3x200GClustered_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx3x200GClustered_s1_main_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx3x200GInterleaved_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx3x200GInterleaved_s1_main_S4x6 | allowed-only | run end (cycles 332 vs 331) | - | - |
| S4x6 | rnd_mx3x200GRandom_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx3x200GRandom_s1_main_S4x6 | allowed-only | run end (cycles 335 vs 334) | - | - |
| S4x6 | rnd_mx3x400GClustered_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx3x400GClustered_s1_main_S4x6 | allowed-only | run end (cycles 335 vs 334) | - | - |
| S4x6 | rnd_mx3x400GInterleaved_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx3x400GInterleaved_s1_main_S4x6 | allowed-only | run end (cycles 308 vs 307) | - | - |
| S4x6 | rnd_mx3x400GRandom_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx3x400GRandom_s1_main_S4x6 | allowed-only | run end (cycles 343 vs 342) | - | - |
| S4x6 | rnd_mx4x200GClustered_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx4x200GClustered_s1_main_S4x6 | allowed-only | run end (cycles 319 vs 318) | - | - |
| S4x6 | rnd_mx4x200GInterleaved_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx4x200GInterleaved_s1_main_S4x6 | allowed-only | run end (cycles 339 vs 338) | - | - |
| S4x6 | rnd_mx4x200GRandom_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx4x200GRandom_s1_main_S4x6 | allowed-only | run end (cycles 334 vs 333) | - | - |
| S4x6 | rnd_mx4x400GClustered_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx4x400GClustered_s1_main_S4x6 | allowed-only | run end (cycles 280 vs 279) | - | - |
| S4x6 | rnd_mx4x400GClustered_s2_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx4x400GClustered_s2_main_S4x6 | allowed-only | run end (cycles 324 vs 323) | - | - |
| S4x6 | rnd_mx4x400GClustered_s3_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx4x400GClustered_s3_main_S4x6 | allowed-only | run end (cycles 296 vs 295) | - | - |
| S4x6 | rnd_mx4x400GInterleaved_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx4x400GInterleaved_s1_main_S4x6 | allowed-only | run end (cycles 333 vs 332) | - | - |
| S4x6 | rnd_mx4x400GInterleaved_s2_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx4x400GInterleaved_s2_main_S4x6 | allowed-only | run end (cycles 338 vs 337) | - | - |
| S4x6 | rnd_mx4x400GInterleaved_s3_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx4x400GInterleaved_s3_main_S4x6 | allowed-only | run end (cycles 315 vs 314) | - | - |
| S4x6 | rnd_mx4x400GRandom_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mx4x400GRandom_s1_main_S4x6 | allowed-only | run end (cycles 305 vs 304) | - | - |
| S4x6 | rnd_mxPm8Interleaved_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mxPm8Interleaved_s1_main_S4x6 | allowed-only | run end (cycles 359 vs 358) | - | - |
| S4x6 | rnd_mxPm8Interleaved_s2_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mxPm8Interleaved_s2_main_S4x6 | allowed-only | run end (cycles 341 vs 340) | - | - |
| S4x6 | rnd_mxPm8Interleaved_s3_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mxPm8Interleaved_s3_main_S4x6 | allowed-only | run end (cycles 345 vs 344) | - | - |
| S4x6 | rnd_mxPm8Random_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mxPm8Random_s1_main_S4x6 | allowed-only | run end (cycles 340 vs 339) | - | - |
| S4x6 | rnd_mxPm8Random_s2_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mxPm8Random_s2_main_S4x6 | allowed-only | run end (cycles 356 vs 355) | - | - |
| S4x6 | rnd_mxPm8Random_s3_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mxPm8Random_s3_main_S4x6 | allowed-only | run end (cycles 361 vs 360) | - | - |
| S4x6 | rnd_mxPmMix_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mxPmMix_s1_main_S4x6 | allowed-only | run end (cycles 320 vs 319) | - | - |
| S4x6 | rnd_mxPmMix_s2_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mxPmMix_s2_main_S4x6 | allowed-only | run end (cycles 303 vs 302) | - | - |
| S4x6 | rnd_mxPmMix_s3_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mxPmMix_s3_main_S4x6 | allowed-only | run end (cycles 339 vs 338) | - | - |
| S4x6 | rnd_mxRandomMix1_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mxRandomMix1_s1_main_S4x6 | allowed-only | run end (cycles 318 vs 317) | - | - |
| S4x6 | rnd_mxRandomMix2_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mxRandomMix2_s1_main_S4x6 | allowed-only | run end (cycles 365 vs 364) | - | - |
| S4x6 | rnd_mxRandomMix3_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mxRandomMix3_s1_main_S4x6 | allowed-only | run end (cycles 294 vs 293) | - | - |
| S4x6 | rnd_mxRandomMix4_s1_lb_S4x6 | identical | - | - | - |
| S4x6 | rnd_mxRandomMix4_s1_main_S4x6 | allowed-only | run end (cycles 353 vs 352) | - | - |
| S4x6 | sweep_PM1_129B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM1_1518B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM1_64B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM1_65B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM1_66B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM1_67B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM1_68B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM1_69B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM1_70B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM1_71B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM1_72B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM1_9216B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM4_129B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM4_1518B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM4_64B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM4_65B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM4_66B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM4_67B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM4_68B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM4_69B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM4_70B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM4_71B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM4_72B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PM4_9216B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PMMIX_129B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PMMIX_1518B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PMMIX_64B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PMMIX_65B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PMMIX_66B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PMMIX_67B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PMMIX_68B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PMMIX_69B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PMMIX_70B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PMMIX_71B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PMMIX_72B_S4x6 | identical | - | - | - |
| S4x6 | sweep_PMMIX_9216B_S4x6 | identical | - | - | - |
| S4x6 | cov_tx_fault_chain_S4x6 | allowed-only | run end (cycles 223 vs 222) | - | - |
| S4x6 | cov_tx_fault_pace_S4x6 | allowed-only | run end (cycles 222 vs 221) | - | - |
| S4x6 | cov_tx_stress_chain_s1_S4x6 | allowed-only | run end (cycles 283 vs 282) | - | - |
| S4x6 | cov_tx_stress_chain_s2_S4x6 | allowed-only | run end (cycles 499 vs 498) | - | - |
| S4x6 | cov_tx_stress_chain_s3_S4x6 | allowed-only | run end (cycles 167 vs 166) | - | - |
| S4x6 | cov_tx_stress_pace_s1_S4x6 | allowed-only | run end (cycles 305 vs 304) | - | - |
| S4x6 | cov_tx_stress_pace_s2_S4x6 | allowed-only | run end (cycles 210 vs 209) | - | - |
| S4x6 | cov_tx_stress_pace_s3_S4x6 | allowed-only | run end (cycles 259 vs 258) | - | - |
| S4x6 | pwr_rnd_mx4x200GInterleaved_s1_main_S4x6 | allowed-only | run end (cycles 339 vs 338) | - | - |
| S4x6 | rst_rnd_mx4x200GInterleaved_s1_main_S4x6 | allowed-only | run end (cycles 431 vs 430) | - | - |
