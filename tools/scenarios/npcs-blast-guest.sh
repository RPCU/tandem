# As a guest of a replayed host whose NPC's grenade blast, then pressure wave, hits our V: each runs on our V by our game's rules (the attack's own record) and lowers its health
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-05 (passes.txt, instance a)
# combat-coverage.md ("Area attacks, explosions, fire": `PlayerHit`, the
# target's side on the guest). The mock host's NPC names the game's own
# records (Attacks.FragGrenade, Attacks.PressureWave): no stand-in.
ensure join
for kind in explosion pressure; do
  query before health
  mark
  host_world recordings/npcs.rec --mode idle --body female --hit-you 4 --hit-you-kind "$kind"
  expect 'in the session as player' 30
  expect 'puppet 6[0-9]{4}: controller handed to the engine' 30
  expect_peer "npc [0-9]+ hit player [0-9]+ for 30 physical \\($kind\\)" 15
  expect 'npcs: hit by npc [0-9]+: 30(\.0+)? physical' 10
  expect 'combat: npc hit applied to our V: [0-9.]+ damage, health [0-9.]+ -> [0-9.]+' 10
  reject 'combat: attack .* unknown here'
  reject 'npc hit on our V dealt no damage'
  query low health low
  expect_changed "$before" "$low" down
  # Two hits at most: stop the host, heal for the next.
  mark
  pkill -x tandem-peer
  expect 'session ended' 60
  cmd god heal
  expect 'god heal: health full' 10
done
reject 'watchdog: game thread silent'
