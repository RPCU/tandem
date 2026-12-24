# Two games, the host's enemy damage rule: one ganger, the same gun and distance, shoots the host's V then the guest's at x1.0 and at x2.0, and its grenade goes off at each; on each game the damage of its hits is read just before and just after the rule (exactly twice, once), a fall at x2.0 and every hit at x1.0 are left alone; the guest gone, the host is at x1.0 again
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
allow_fallback "hit shown by twitch"
ensure host
cmd coop set enemy_damage 1.00
expect 'setting: enemy_damage = 1\.00' 10
partner_join
expect_partner "outcomes: the host's rules: .*enemy damage x1\.0" 20
cmd god on
pcmd god on
# (Not killed, their health still falls: god mode's floor.)

# fight SIDE WHO: a ganger at the test field shoots WHO's V: its first hits.
fight() {
  mark
  pmark
  cmd npc threats spawn "$1"
}
stop() {
  cmd npc hostile clear
  pause 3 # settle: the ganger gone on both games, its last bullets landed
}

# ---- x1.0: nothing multiplied, on either game ----
fight puppets
expect_partner 'combat: npc hit applied to our V: [0-9.]+ damage' 30
reject_partner 'combat: enemy damage x'
stop
cmd npc hostile
expect 'npc hostile: now hostile' 13
expect 'hit taken: our V' 30
reject 'combat: enemy damage x'
stop

# ---- x2.0, changed while they play: both Vs' hits, each once ----
mark
pmark
cmd coop set enemy_damage 2.00
expect "outcomes: enemies' hits on our V: x2(\.0+)? \(2 players\)" 10
expect_partner "outcomes: enemies' hits on our V: x2(\.0+)? \(2 players\)" 10
fight puppets
expect_partner 'combat: enemy damage x2(\.0+)?: [0-9.]+ -> [0-9.]+ on our V' 30
stop
cmd npc hostile
expect 'combat: enemy damage x2(\.0+)?: [0-9.]+ -> [0-9.]+ on our V' 30
stop
# Each line's second number is twice its first, and no hit is told twice.
twice() {
  awk '/combat: enemy damage x/ {
    for (i = 1; i <= NF; i++) if ($i == "->") { n++; if ($(i-1) > 0 && ($(i+1) / $(i-1) < 1.99 || $(i+1) / $(i-1) > 2.01)) bad++ }
  } END { exit !(n > 0 && bad == 0) }'
}
happened "$(since | grep -c 'hit taken: our V' || true)" 'enemy hits on the host'"'"'s V at x2'
happened "$(psince | grep -c 'combat: npc hit applied to our V' || true)" 'enemy hits on the guest'"'"'s V at x2'
since | twice || fail "a hit on the host's V was not multiplied by two, once"
psince | twice || fail "a hit on the guest's V was not multiplied by two, once"
# ---- its grenade, which names no weapon: on the host's V, then sent to the guest's ----
mark
pmark
cmd npc hostile
expect 'npc hostile: now hostile' 13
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

mark
pmark
note "ours: $(since | grep -aoE 'enemy damage x.* on our V' | tail -2 | tr '\n' '|')"
note "partner's: $(psince | grep -aoE 'enemy damage x.* on our V' | tail -2 | tr '\n' '|')"

# ---- the guest gone: a solo game's ----
mark
pcmd coop leave
expect "outcomes: enemies' hits on our V: x1(\.0+)? \(1 players\)" 20
cmd coop set enemy_damage 1.00
expect 'setting: enemy_damage = 1\.00' 10
cmd god off
reject 'watchdog: game thread silent'
