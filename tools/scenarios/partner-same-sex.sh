# A partner with a man's V on our man's game, in another skin, hair and face: his own look alone, each part of his head and hair on his body once, never our V's under it; the same on the body built again as his look changes
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-26 (#1467)
# V's template puts our own V's look on a body of our V's sex as it starts
# (research appearance.md §13.520): both test Vs were alike, and nobody saw it
# (logs of 2026-12-24: each part twice). Our V must be a man.
# To look at (partner-same-sex-1, -2): a dark man with the creator's hair and
# face, nothing of our V's pale skin or hair at his neck, brow, ears or hands;
ensure host
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
mkdir -p "$out"
bodies=0
# once N: his body, each part of his head on it once.
once() {
  local parts line twice
  expect 'player [0-9]+: one look on its body' 10
  query parts parts
  [ "$parts" != none ] || fail "no partner's body to look at"
  synced
  line=$(since | grep -aE "puppet parts: player [0-9]+'s meshes:" | tail -1 | sed "s/.*meshes: *//")
  printf '%s\n' "$line" >"$out/meshes-$1.txt"
  grep -qE 'MorphTargetSkinnedMesh7243|_basehead' <<<"$line" || fail "body $1: no head among its parts"
  twice=$(tr ' ' '\n' <<<"$line" | grep -E '^(hh_|ht_|MorphTarget|h0_|t0_000_pma_base__full|a0_|beard)' | LC_ALL=C sort | uniq -d | tr '\n' ' ')
  [ -z "$twice" ] || fail "body $1 wears these twice, ours under his: $twice"
  bodies=$((bodies + 1))
  aim_at_partner ours tandem-peer
  shot "partner-same-sex-$1"
}
mark
peer join "$address" --mode front --ahead 1.4 --body male --look random --look-keys creator --skin 05_bl_espresso --seed 21 --look-change 25
expect 'joined \(player [0-9]+' 20
expect 'player [0-9]+: their look \([1-9][0-9]* keys scheduled' 30
expect 'own look: entity [0-9a-f]+ starts with nothing of our V.s look' 5
expect 'player [0-9]+: shown [0-9.]+ s after its look' 10
pause 3 # settle: every part of his head loaded
once 1
mark
expect 'player [0-9]+: their look changed: its body built again for it' 40
expect 'own look: entity [0-9a-f]+ starts with nothing of our V.s look' 20
expect 'player [0-9]+: shown [0-9.]+ s after its look' 20
pause 3 # settle: the new body's parts loaded
once 2
reject 'engine: .*own look off'
happened "$bodies" "bodies of a partner of our V's sex, his own look alone"
reject 'watchdog: game thread silent'
