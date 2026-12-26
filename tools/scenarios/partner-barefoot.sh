# A partner with a woman's V takes her shoes off: her body wears one pair of feet, raised in her shoes, then flat and bare, never both
# shellcheck shell=bash disable=SC2317,SC2154
# Her look carries both pairs (research appearance.md §13.519) and both were
# put on her until 2026-12-26: raised feet inside the bare ones.
# To look at (partner-barefoot-shoes, -bare): two feet each time; bare, flat on
# the ground, no heel or toes of another pair through them.
ensure host
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
mark
peer join "$address" --mode front --ahead 2 --body female --voice female --look random --seed 7 --barefoot 25
expect 'joined \(player [0-9]+' 20
expect 'player [0-9]+: their feet in shoes \([1-9] keys\)' 30
expect 'player [0-9]+: shown [0-9.]+ s after its look' 10
# feet: how many raised pairs (one more whole body) and flat pairs she wears.
feet() {
  local parts line
  query parts parts
  [ "$parts" != none ] || fail "no partner's body to look at"
  synced
  line=$(since | grep -aE "puppet parts: player [0-9]+'s meshes:" | tail -1 | sed "s/.*meshes: *//" | tr ' ' '\n')
  worn="body $(grep -c '^t0_000_pwa_base__full$' <<<"$line") flat $(grep -c 'cs_flat' <<<"$line")"
}
pause 3 # settle: every part of her loaded
feet
expect_value "$worn" = 'body 2 flat 0'
aim_at_partner ours tandem-peer
shot partner-barefoot-shoes
mark
expect_peer 'barefoot: our shoes off' 40
expect 'player [0-9]+: their feet bare \([1-9] keys\)' 10
reject 'their look changed: its body built again for it'
pause 3 # settle: the other pair loaded, the first gone
feet
expect_value "$worn" = 'body 1 flat 1'
aim_at_partner ours tandem-peer
shot partner-barefoot-bare
happened 2 'pairs of feet, one at a time'
reject 'watchdog: game thread silent'
