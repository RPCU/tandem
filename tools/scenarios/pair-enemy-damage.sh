# Two games, the host's enemy damage rule: one ganger with the same gun, in the open, shoots the host's V then the guest's at x1.0 and at x2.0, and its grenade goes off at each; on each game the damage of its hits is read just before and just after the rule (exactly twice, once), a fall at x2.0 and every hit at x1.0 are left alone; the guest gone, the host is at x1.0 again
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
allow_fallback "hit shown by twitch"
ensure host
cmd coop set enemy_damage 1.00
expect 'setting: enemy_damage = 1\.00' 10
partner_join
expect_partner "outcomes: the host's rules: .*enemy damage x1\.0" 20
# Hit, never killed. (`god on` makes a V invulnerable: the game deals its hits
# no damage, and no line of them comes; the run of 2026-12-24.)
cmd god immortal
expect 'god immortal: immortal true' 5
pcmd god immortal
expect_partner 'god immortal: immortal true' 5

stop() {
  cmd npc hostile clear
  pause 3 # settle: the ganger gone on both games, its last bullets landed
}
# The gangers fight in the open: one that took cover stood with its muzzle in
# a container, and no shot of its proxy left it (2026-12-24).
open_field() {
  pause 2 # settle: the ganger spawned before its cover is taken from it
  cmd npc hostile open
  expect 'npc hostile open: [1-9][0-9]* of [1-9][0-9]* test NPC\(s\) use no cover' 5
}
# guest_fight: a ganger 4 m beside the guest's V shoots it, from a spot whose
# first metre is free there: its first shots leave the muzzle on the guest's
# game (its probe says where the world stops one). Another spot else.
free='7 0'
guest_fight() {
  local at
  for at in "$free" '0 7' '-7 0' '0 -7'; do
    pat "$(spot test-field | awk -v d="$at" '{ split(d, o, " "); print $1 + o[1], $2 + o[2], $3, $4 }')"
    pcmd god heal
    mark
    pmark
    cmd npc threats spawn puppets side one
    expect 'threats: 1 hostile ' 10
    open_field
    expect_partner "shots: npc [0-9]+'s shot at us fired from its proxy" 40
    pause 2 # settle: its first burst, whose shots say what stops them
    if ! psince | has -E "'s shot at us stops in the world 0\.[0-9]+ m from its proxy's muzzle"; then
      free=$at
      return 0
    fi
    note "the ganger's muzzle is not free with the guest at $at of the test field: another spot"
    stop
  done
  fail "no spot round the test field leaves the ganger's muzzle free on the guest's game"
}
# host_fight: a ganger in sight of our V shoots it.
host_fight() {
  cmd god heal
  mark
  pmark
  cmd npc hostile in sight
  expect 'npc hostile: in sight at ' 5
  expect 'npc hostile: now hostile' 13
  open_field
}
# A shot at the guest's V is its own game's to decide (the owner hands it over).
guest_hit="shots: npc [0-9]+'s shot hit our V"

# ---- x1.0: nothing multiplied, on either game ----
guest_fight
expect_partner "$guest_hit" 40
staged # (nobody shot, or no free spot: no verdict on the multiplier)
reject_partner 'combat: enemy damage x'
stop
host_fight
expect 'hit taken: our V' 40
reject 'combat: enemy damage x'
stop

# ---- x2.0, changed while they play: both Vs' hits, each once ----
mark
pmark
cmd coop set enemy_damage 2.00
expect "outcomes: enemies' hits on our V: x2(\.0+)? \(2 players\)" 10
expect_partner "outcomes: enemies' hits on our V: x2(\.0+)? \(2 players\)" 10
guest_fight
expect_partner 'combat: enemy damage x2(\.0+)?: [0-9.]+ -> [0-9.]+ on our V' 40
expect_partner "$guest_hit" 10
stop
at_guest=$(psince | grep -a 'combat: enemy damage x' || true)
host_fight
expect 'combat: enemy damage x2(\.0+)?: [0-9.]+ -> [0-9.]+ on our V' 40
stop
at_host=$(since | grep -a 'combat: enemy damage x' || true)
# Each line's second number is twice its first, and no hit is told twice.
twice() {
  awk '/combat: enemy damage x/ {
    for (i = 1; i <= NF; i++) if ($i == "->") { n++; if ($(i-1) > 0 && ($(i+1) / $(i-1) < 1.99 || $(i+1) / $(i-1) > 2.01)) bad++ }
  } END { exit !(n > 0 && bad == 0) }'
}
twice <<<"$at_host" || fail "a hit on the host's V was not multiplied by two, once"
twice <<<"$at_guest" || fail "a hit on the guest's V was not multiplied by two, once"
# said LINES: the first two, for the report.
said() { grep -aoE 'enemy damage x.* on our V' <<<"$1" | head -2 | tr '\n' '|'; }
note "shots at x2: ours $(said "$at_host") the guest's $(said "$at_guest")"
# ---- its grenade, which names no weapon: on the host's V, then sent to the guest's ----
host_fight
cmd npc hostile blast
expect 'npc hostile blast: at our V, started true' 5
expect 'combat: enemy damage x2(\.0+)?: .* on our V \(type 3\)' 10
cmd npc hostile blast puppet
expect "npc hostile blast: at the partner's puppet, started true" 5
expect_partner 'combat: enemy damage x2(\.0+)?: .* on our V \(type 3\)' 10
stop
# Twice, or less where the one-shot share holds it, never less than it was.
upto_twice() {
  awk '/combat: enemy damage x.*\(type 3\)/ {
    for (i = 1; i <= NF; i++) if ($i == "->") { n++; if ($(i-1) > 0 && ($(i+1) / $(i-1) < 0.99 || $(i+1) / $(i-1) > 2.01)) bad++ }
  } END { exit !(n > 0 && bad == 0) }'
}
since | upto_twice || fail "a grenade on the host's V was multiplied by more than two, or lowered"
psince | upto_twice || fail "a grenade on the guest's V was multiplied by more than two, or lowered"

# ---- a fall: nobody's hit ----
cmd god heal
expect 'god heal: health full' 10
query before health
query here position
read -r x y z _ <<<"$here"
mark
cmd teleport "$x $y $(awk -v z="$z" 'BEGIN { print z + 9 }')"
expect 'teleport: settled at' 30
query after health low
expect_changed "$before" "$after" down
reject 'combat: enemy damage x'

# ---- the guest gone: a solo game's ----
pcmd god off
mark
pcmd coop leave
expect "outcomes: enemies' hits on our V: x1(\.0+)? \(1 players\)" 20
cmd coop set enemy_damage 1.00
expect 'setting: enemy_damage = 1\.00' 10
cmd god off
reject 'watchdog: game thread silent'
