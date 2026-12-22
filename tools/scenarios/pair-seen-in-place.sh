# Two games: a guest that joins where it already stands, its puppet spawned there and never teleported, is seen by the host's gangers (detection, visible true, their trace reaching it), its visible object lifted to its chest
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-22 (instances a and c)
# combat::PuppetSightHeight, Stealth.reds Lift, research §13.444. The blind
# start of pair-blade-deflect 2026-12-22 09:47 (after pair-aggro): the
# partner's V stood 7 m from the test field when it joined, so its puppet
# was spawned there (a spawn puts a body on the ground its own way) instead
# of teleported there (exactly where its V stands). Every NPC's trace
# stopped 2.6 to 3.1 mm under the floor just before the puppet's feet,
# where its visible object was, and its knife blows never came.
allow_fallback "hit shown by twitch"
ensure host
partner_join
# The partner leaves, stands 7 m off on its own and joins again from there:
# its new puppet is spawned where its V stands.
pcmd coop leave
expect 'player [0-9]+ left' 13
pat "$(spot test-field | awk '{ print $1 + 7, $2, $3, $4 }')"
mark
pmark
pcmd coop join "127.0.0.1:$game_port"
expect_partner 'in the session as player [0-9]+' 30
expect 'joined \(player [0-9]+' 15
expect_partner '(travel: arrived next to|arrival: beside .* already|arrival: given up)' 90
expect "stealth: player [0-9]+'s puppet [0-9]+: its visible object 1\.[0-9]+ m over its feet" 10
pause 3 # settle: the puppet at rest where it was spawned before the gangers; no line shows it
note "the new puppet's teleports since its spawn: $(since | grep -cE 'puppet [0-9]+: body .* teleport #') (0: the blind start)"
cmd god on
pcmd god on
mark
cmd npc threats spawn puppets side
expect "npc hostile: combat target player [0-9]+'s puppet" 20
# Seen by its senses: its visible object traced (raised to its chest),
# within 15 s of the gangers' spawn (they read it seen within 5 s on a
# teleported body).
expect "npc hostile: .*player [0-9]+: attitude [0-9]+, detection [0-9.]+, visible true, its visible object on true, 1\.[0-9]+ m from the body" 15
note "trace ends: $(since | grep -oE 'trace end [0-9.e+]+ m short' | sort | uniq -c | sort -rn | head -4 | tr -s ' ' | tr '\n' ';')"
reject "npc hostile: .*visible false, its visible object on true, 0\.000000 m from the body"
cmd npc hostile clear
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
