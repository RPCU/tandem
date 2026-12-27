# As the host, who is paid for a ganger: one a guest brings down alone pays our V nothing; one both hit and the guest brings down pays our V its level XP and street cred, once; one both hit and our V brings down pays our V the same XP, once
# shellcheck shell=bash disable=SC2317,SC2154
# progression.md, "XP rules" (combat::TookPartIn, Assists.reds). A mock guest
# has no XP of its own: our V stands on both sides in turn, the one who
# finished it and the one who only helped. Three gangers of one record, so the
# game's own reward for each is the same XP; street cred is drawn at random.
# The mock guest's hits name no attack record: the game stands one in.
allow_fallback "record substituted"
ganger=Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
ensure host
cmd god on
# Alone with the gangers: the police of a gunfight pay too.
cmd police off
expect 'police: off for the test' 5
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --hit-npcs 2 --hit-record "$ganger"
expect 'joined \(player [0-9]+' 20
guest=$(since | grep -aoE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')

# next_ganger: a ganger of ours in sight, known to the guest, which hits it
# every 2 s; its number in `npc`.
next_ganger() {
  mark
  cmd npc hostile in sight
  expect 'npc hostile: .* spawning \(true\)' 10
  expect 'outcomes: [0-9]+ struck by player [0-9]+: [0-9.]+ of [0-9.]+ health' 40
  npc=$(since | grep -aoE 'outcomes: [0-9]+ struck by player [0-9]+' | tail -1 | grep -oE '^outcomes: [0-9]+' | grep -oE '[0-9]+$')
}
paid="npcs: npc [0-9]+ brought down by player [0-9]+: our V paid its level XP and street cred"

# ---- the guest alone: nothing for our V, though it stands in the fight ----
query xp0 xp
query cred0 cred
next_ganger
expect "npcs: $npc died \(killer: player $guest\)" 90
pause 4 # settle: a reward, were one due, is given by a queued event
query xp1 xp
query cred1 cred
happened 1 'enemy the guest brought down alone'
expect_changed "$xp0" "$xp1" same
expect_changed "$cred0" "$cred1" same
reject "$paid"
cmd npc hostile clear

# ---- both hit it, the guest brings it down: our V is paid, once ----
next_ganger
cmd npc hostile hurt 120
expect 'npc hostile hurt: our V hits 1 for 120' 5
expect "npcs: $npc died \(killer: player $guest\)" 90
expect "npcs: npc $npc brought down by player $guest: our V paid its level XP and street cred \(it took [0-9]+ % of its health\)" 5
pause 4 # settle: the reward's queued events, a second one too were there one
query xp2 xp
query cred2 cred
happened 1 'enemy both hit, brought down by the guest'
expect_changed "$xp1" "$xp2" up
expect_changed "$cred1" "$cred2" up
[ "$(since | grep -acE "$paid" || true)" = 1 ] || miss "paid $(since | grep -acE "$paid" || true) times for one enemy"
cmd npc hostile clear

# ---- both hit it, our V brings it down: the game's own pay, once ----
next_ganger
cmd npc hostile kill
expect 'npc hostile kill: 1 killed' 5
expect "npcs: $npc died \(killer: player 1\)" 15
pause 4 # settle: as above
query xp3 xp
query cred3 cred
happened 1 'enemy both hit, brought down by our V'
expect_changed "$xp2" "$xp3" up
expect_changed "$cred2" "$cred3" up
reject "$paid"
note "level XP: helping $((xp2 - xp1)), finishing $((xp3 - xp2)); street cred: $((cred2 - cred1)), $((cred3 - cred2))"
# The same reward, whoever finished it (a tenth apart at most: our V may have
# passed a level between the two).
awk -v a="$((xp2 - xp1))" -v b="$((xp3 - xp2))" 'BEGIN { exit !(b > 0 && a / b > 0.9 && a / b < 1.1) }' ||
  miss "helping paid $((xp2 - xp1)) XP, finishing $((xp3 - xp2)): not the same reward"
cmd npc hostile clear
cmd god off
reject 'watchdog: game thread silent'
