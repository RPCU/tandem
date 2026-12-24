# Two games, enemies shooting at a V in its car: the guest at its own wheel, then the host at its own; each car loses health on its driver's game by the game's own numbers, the other game is told, and how many of the shots meant to land hit the seated V is counted; then the host rides in the guest's car and a shot at it hurts that car on the guest's game
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# vehicle-combat.md, "An NPC's shot that strikes a player's car". Until it was
# mended a guest's car took none of these shots (2026-12-24).
allow_fallback "hit shown by twitch"
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
cmd police off
expect 'police: off for the test' 5
pcmd police off
expect_partner 'police: off for the test' 5
# Hit, never killed (`god on` would hide a hit: no damage, no line).
cmd god immortal
expect 'god immortal: immortal true' 5
pcmd god immortal
expect_partner 'god immortal: immortal true' 5
# enemy WHOM: one ganger in sight, in the open, hostile to our V or (puppets)
# to the partner's alone.
enemy() {
  mark
  pmark
  # shellcheck disable=SC2086 # (the words, split)
  cmd npc hostile $1 in sight
  expect 'npc hostile: in sight at ' 5
  expect 'npc hostile: .* spawning \(true\)' 10
  pause 2 # settle: the ganger spawned before its cover is taken from it
  cmd npc hostile open
  expect 'npc hostile open: [1-9][0-9]* of [1-9][0-9]* test NPC\(s\) use no cover' 5
}
over() {
  cmd npc hostile clear
  pause 3 # settle: the ganger gone on both games, its last bullets landed
}

# ---- the guest at its own wheel ----
take_car partner
await_value driver '~' ' seat_front_left ' 30 mounted player "$pid"
enemy puppets
hit="combat: an enemy's shot at us hit our car: [1-9][0-9.]* damage, health [0-9.]+"
expect_partner "$hit" 60
expect "wheels: vehicle 0x$pid of player $pid: health 0\.[0-9]+" 30
pause 15 # settle: time-based: enough shots to count
shotpair pair-car-shot-guest
over
note "the guest's car: $(psince | grep -aoE "$hit" | sed -n '1p;$p' | tr '\n' '|') $(psince | grep -acE "$hit") hit(s)"
note "the guest's V in its seat: $(psince | grep -ac "'s shot hit our V") hit(s), $(psince | grep -aoE '[0-9]+ so far, [0-9]+ guided, [0-9]+ let land' | tail -1)"
# Each hit the game's own number for a car with a player in it (15, then 1
# until its cooldown is over; a heavy machine gun's 1.3 times that).
psince | grep -aoE "hit our car: [0-9.]+" | awk '{ v = $NF + 0; if (v < 0.9 || v > 19.6) bad++ } END { exit !(NR > 0 && bad == 0) }' ||
  fail "a shot took another number from the guest's car than the game's own"

# ---- our V rides with the guest, the enemy after our V ----
cmd vehicle ride
expect "vehicle ride: in player $pid's car, seat seat_(front_right|back_left|back_right)" 10
enemy ''
if await 'hit taken: our V' 60 >/dev/null; then note "our V in the guest's car is hit"; else note "our V in the guest's car took no hit in 60 s"; fi
note "our shots told to the guest's car: $(psince | grep -acE 'wheels: player 1 hit vehicle [0-9]+ for [1-9]')"
over
cmd vehicle unride
expect 'vehicle ride: out' 10

# ---- the host at its own wheel, to compare ----
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
enemy ''
expect_partner 'wheels: vehicle 0x1 of player 1: health 0\.[0-9]+' 90
note "the host's car, told: $(psince | grep -aoE 'of player 1: health [0-9.]+' | sed -n '1p;$p' | tr '\n' '|')"
note "the host's V in its seat: $(since | grep -ac "hit taken: our V's, by") hit(s)"
shotpair pair-car-shot-host
over

# ---- the guest rides with the host, the enemy after the guest ----
# The host's own shot, fired at the guest's seated puppet for its looks,
# strikes the host's car: dealt there by the game itself, told by nobody.
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_(front_right|back_left|back_right)" 10
enemy puppets
expect_partner "'s shot at us fired from its proxy" 60
pause 15 # settle: time-based: enough shots to count
reject "wheels: player $pid hit vehicle [0-9]+ for [1-9]"
reject_partner "$hit"
note "the host's car with the guest aboard, told: $(psince | grep -aoE 'of player 1: health [0-9.]+' | sed -n '1p;$p' | tr '\n' '|') of $(psince | grep -aoE '[0-9]+ so far, [0-9]+ guided, [0-9]+ let land' | tail -1)"
over
pcmd vehicle unride
expect_partner 'vehicle ride: out' 10
cmd god off
pcmd god off
cmd police on
pcmd police on
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
