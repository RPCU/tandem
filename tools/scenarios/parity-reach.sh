# The parity checker's reach: which classes the targeting query returns within 100 m of our V on foot in a busy street, and how far (parity.md, "Open")
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c)
# A measurement, not a verdict on co-op: the dump is read by
# tools/world-compare.py --reach (per class, its count by distance band
# and the farthest seen). Item drops and props are expected missing. Left
# for later runs: riding, and fighting near devices (the other two
# situations of parity.md). Which spots: REACH_AT ("NAME NAME…", default a
# street and a market of tools/scenarios/fixtures.txt).
ensure off
for name in ${REACH_AT:-niwaki-plaza kabuki-market}; do
  at "$name"
  mark
  cmd parity 100
  expect 'parity: end' 20
  since >"$cache/parity-reach-$name.log"
  note "$name:"
  note "$(python3 tools/world-compare.py --reach "$cache/parity-reach-$name.log" | sed 's/^/    /')"
done
reject 'watchdog: game thread silent'
