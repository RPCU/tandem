# As the host, who is paid for a ganger: one a guest brings down alone, or that our V only grazed, pays our V nothing; one both hit and the guest brings down pays our V its level XP and street cred, once; one our V kills with no hit just after the guest's, or shoots dead with its own gun, pays our V the same XP, once, and is our kill
# shellcheck shell=bash disable=SC2317,SC2154
# progression.md, "XP rules" (combat::TookPartIn, Assists.reds). A mock guest
# has no XP of its own: our V stands on both sides in turn, the one who
# finished it and the one who only helped. Gangers of one record, so the
# game's own reward for each is the same XP; street cred is drawn at random for
# each enemy (its bounty), and what is paid is that enemy's own.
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
# took: the share of its health our V's hits took so far, in `share`.
took() {
  pause 1 # settle: the hit goes through the damage pipeline's jobs
  query share npc "$npc" hurt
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

# ---- our V only grazed it (under a tenth of its health): nothing ----
next_ganger
cmd npc hostile hurt 120
expect 'npc hostile hurt: our V hits 1 for 120' 5
took
expect_value "$share" '>' 0
expect_value "$share" '<' 10
expect "npcs: $npc died \(killer: player $guest\)" 90
pause 4 # settle: as above
query xp1 xp
query cred1 cred
happened 1 "enemy our V only grazed ($share % of its health)"
expect_changed "$xp0" "$xp1" same
expect_changed "$cred0" "$cred1" same
reject "$paid"
cmd npc hostile clear

# ---- both hit it, the guest brings it down: our V is paid, once ----
next_ganger
# (Its armour leaves a hit of 120 some 3 % of its health, 2026-12-27.)
share=0
for _ in 1 2 3 4 5 6 7 8; do
  cmd npc hostile hurt 120
  took
  awk -v s="$share" 'BEGIN { exit !(s < 12) }' || break
done
expect_value "$share" '>=' 12
expect "npcs: $npc died \(killer: player $guest\)" 90
expect "npcs: npc $npc brought down by player $guest: our V paid its level XP and street cred \(it took [0-9]+ % of its health\)" 5
pause 4 # settle: the reward's queued events, a second one too were there one
query xp2 xp
query cred2 cred
happened 1 'enemy both hit, brought down by the guest'
expect_changed "$xp1" "$xp2" up
expect_changed "$cred1" "$cred2" up
query worth npc "$npc" bounty
expect_value "$((cred2 - cred1))" = "$worth"
[ "$(since | grep -acE "$paid" || true)" = 1 ] || miss "paid $(since | grep -acE "$paid" || true) times for one enemy"
cmd npc hostile clear

# ---- our V kills it with no hit (as a takedown, a throw), just after the guest's: the game's own pay, once ----
next_ganger
cmd npc hostile kill
expect 'npc hostile kill: 1 killed' 5
expect "npcs: $npc died \(killer: player 1\)" 15
pause 4 # settle: as above
query xp3 xp
query cred3 cred
happened 1 'enemy the guest hit, killed by our V with no hit'
expect_changed "$xp2" "$xp3" up
expect_changed "$cred2" "$cred3" up
query worth npc "$npc" bounty
expect_value "$((cred3 - cred2))" = "$worth"
reject "$paid"
note "level XP: helping $((xp2 - xp1)), finishing $((xp3 - xp2)); street cred: $((cred2 - cred1)), $((cred3 - cred2))"
# The same reward, whoever finished it (a tenth apart at most: our V may have
# passed a level between the two).
awk -v a="$((xp2 - xp1))" -v b="$((xp3 - xp2))" 'BEGIN { exit !(b > 0 && a / b > 0.9 && a / b < 1.1) }' ||
  miss "helping paid $((xp2 - xp1)) XP, finishing $((xp3 - xp2)): not the same reward"
cmd npc hostile clear

# ---- the guest hit it, our V shoots it dead with its own gun: our kill ----
cmd test give Items.Preset_Lexington_Default
expect 'test give: Items.Preset_Lexington_Default given' 10
mkdir -p "$out"
fell=''
for _ in 1 2 3; do
  query xp4 xp
  next_ganger
  # The guest brings one down in half a minute: a head start for our gun.
  cmd npc hostile hurt 1000
  took
  $game pilot run shoot-hostile >"$out/pilot-gun.log" 2>&1 ||
    note "the pilot: $(grep -E 'FAIL|WARN' "$out/pilot-gun.log" | tail -2 | tr '\n' ' ')"
  fell=$(await "npcs: $npc died \(killer: player [0-9]+\)" 40 || true)
  [[ $fell != *'killer: player 1)'* ]] || break
  note "the guest brought $npc down first: another"
  cmd npc hostile clear
done
if [[ $fell == *'killer: player 1)'* ]]; then
  pause 4 # settle: as above
  query xp5 xp
  happened 1 "enemy the guest hit, brought down by our V's fire"
  expect_changed "$xp4" "$xp5" up
  reject "$paid"
  note "level XP by our gun: $((xp5 - xp4))"
else
  miss "our V's gun: nothing to judge, the guest brought each of three down first"
fi
cmd npc hostile clear
cmd god off
reject 'watchdog: game thread silent'
