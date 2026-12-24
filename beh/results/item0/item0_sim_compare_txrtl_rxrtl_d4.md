# Simulation-only dump comparison, variant txrtl_rxrtl_d4

2026-12-24 17:07; runs: --kinds card,random,sweep,cov,reset; build: Verilator 5.046 regression build; run: none for seeds None; simulation only. Each boundary dump is compared byte for byte (uncompressed) with the judged dump in ../../pilotB_ref/mac_top_pack_unpack_pilot/beh/run/dump_txrtl_rxrtl/.

| Seed | Build | Runs | Sim pass | Identical | Differ | No judged dump |
| --- | --- | --- | --- | --- | --- | --- |
| None | S16x2 | 241 | 241 | 241 | 0 | 0 |
| None | S8x4 | 237 | 237 | 237 | 0 | 0 |
| None | S4x6 | 237 | 237 | 237 | 0 | 0 |

Differing dumps: 0

