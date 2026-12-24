Pilot A formal model files vendored unchanged from
architect-chips/eth_mac_crc at commit 78699b6 (spec/formal/Spec/Types.lean and
Reference.lean), so Pilot B's crc32 does not change when Pilot A does.
Regenerate with:
  git -C ~/eth_mac_crc_pilot archive --prefix=eth_mac_crc_pilot/ 78699b6 \
    spec/formal/Spec/Types.lean spec/formal/Spec/Reference.lean | tar -x -C .
