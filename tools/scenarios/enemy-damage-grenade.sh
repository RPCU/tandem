# As a guest, the host's enemy damage rule at x2 on a grenade: its NPC's blast at our V is multiplied once, up to two times and never less than it was, on our game
# shellcheck shell=bash disable=SC2317,SC2154
# The shots of the rule are pair-enemy-damage's, on two games. The mock
# host's NPC names the game's own grenade (Attacks.FragGrenade), as
# npcs-blast-guest.
ensure join
cmd god immortal
expect 'god immortal: immortal true' 5
cmd god heal
mark
host_world recordings/npcs.rec --mode idle --body female --enemy-damage 2 --hit-you 4 --hit-you-kind explosion
expect 'in the session as player' 30
expect "outcomes: enemies' hits on our V: x2(\.0+)? \(2 players\)" 20
expect_peer 'npc [0-9]+ hit player [0-9]+ for 30 physical \(explosion\)' 25
expect 'npcs: hit by npc [0-9]+: 30(\.0+)? physical' 10
happened "$(since | grep -cE 'npcs: hit by npc [0-9]+: 30(\.0+)? physical' || true)" 'hits of a grenade on our V at x2'
expect 'combat: enemy damage x2(\.0+)?: [0-9.]+ -> [0-9.]+ on our V \(type 3\)' 10
expect 'combat: npc hit applied to our V: [0-9.]+ damage' 10
note "$(since | grep -aoE 'enemy damage x.* on our V.*' | head -2 | tr '\n' '|')"
# Twice, or less where the one-shot share holds it, never less than it was.
since | awk '/combat: enemy damage x/ {
  for (i = 1; i <= NF; i++) if ($i == "->") { n++; if ($(i-1) > 0 && ($(i+1) / $(i-1) < 0.99 || $(i+1) / $(i-1) > 2.01)) bad++ }
} END { exit !(n > 0 && bad == 0) }' || fail "a grenade was multiplied by more than two, or lowered"
cmd god off
reject 'watchdog: game thread silent'
