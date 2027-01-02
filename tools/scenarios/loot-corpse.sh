# As a guest: a proxy we kill holds its owner's list, not our game's own roll, and leaves a bag when the host's body goes
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-22 (sweep)
ensure join
peer host --mode idle --body male --replay recordings/npcs.rec --remove-corpses 15 --loot-body Items.FirstAidWhiffV0
expect 'puppet 6[0-9]{4}: clips walk' 60
# A ganger, not the nearest proxy: a crowd record rolls no loot
# (LightCrowd, HomelessMan, TenantMale: 0 items), and npcs-host records
# npcs.rec anew with whatever the street holds beside its 3 gangers
# (2026-12-07: a crowd NPC nearest, its corpse empty, so already looted).
cmd npc punch ganger
expect "npc punch: [0-9]+ $RECORD" 5
expect 'combat: instant kill on proxy [0-9]+, for the host' 10
expect 'npcs: proxy [0-9]+ died, our kill' 10
# Its death rolled its loot in our game, from its own record.
expect "loot: proxy corpse $RECORD: [1-9][0-9]* item\(s\), [0-9]+ important" 5
reject 'loot: proxy corpse .*rolled here'
# Its owner says what it holds: that list takes our roll's place.
expect_peer 'asked about, our list: Items.FirstAidWhiffV0 x1' 10
expect 'loot: thing [0-9]+:.* change\(s\) to our copy, 1 stack\(s\) in it' 10
cmd loot corpse
expect "loot corpse: $RECORD [0-9.]+ m away, loot rolled true, looted false" 10
expect 'loot corpse:   Items.FirstAidWhiffV0 x1' 5
shot loot-corpse
# The host's body goes: what the proxy still holds is left as a bag.
expect_peer "npc [0-9]+'s body taken away" 20
expect "loot: proxy corpse $RECORD gone, its loot left as a bag" 10
reject 'watchdog: game thread silent'
