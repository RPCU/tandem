# Two games, real gangers: the host's hostiles pick the guest's V (its puppet) as their target and attack it, guns then melee; on the guest the copies fire at its own V and its health drops; both screens show the same NPC facing the same V; then the reverse, gangers the guest's game runs (regions) attacking the host's V
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# To look at (the shots, taken at one moment on both games, each V turned
# to its nearest hostile): pair-combat-guns and pair-combat-melee, the
# host's gangers on the partner's V; pair-combat-reverse, the partner's
# gangers on our V.
# Not what this tests, and open (degradations.md): a hit the game's hit
# reaction lets pass (its pacing, two bullets in one frame) is shown on the
# puppet as its own twitch; once in a fight of dozens (2026-11-28).
allow_fallback "hit shown by twitch"
ensure host
partner_join
cmd god on
# The two Vs 7 m apart, the gangers to the side of the one they attack:
# from them the other V is some 60° off, so whom they face is told.
pat "$(spot test-field | awk '{ print $1 + 7, $2, $3, $4 }')"
pause 3
# ---- (1) the host's gangers, guns, on the partner ----
pquery before health points
mark
pmark
cmd npc threats spawn puppets side
expect 'threats: 2 hostiles .*by player [0-9]+.s puppet' 10
# (a) On our game: the puppet is their top threat and their combat target.
expect "npc hostile: combat target player [0-9]+'s puppet" 20
cmd npc threats
expect 'threats: npc [0-9]+ top player [0-9]+ ' 10
# (b) On the partner: the copies fire at its own V, and the hits land.
expect_partner 'shots: npc [0-9]+.s shot at us fired from its proxy' 20
expect_partner 'shots: npc [0-9]+.s shot hit our V' 20
# (c) At that moment, on both games: both gangers face the partner's V.
cmd npc threats facing
pcmd npc threats facing
expect 'threats: facing done, 2 hostile\(s\): [0-9] face our V, 2 face player [0-9]+' 5
expect_partner 'threats: facing done, 2 hostile\(s\): 2 face our V, [0-9] face player [0-9]+' 5
cmd npc threats look
pcmd npc threats look
pause 1
shotpair pair-combat-guns
pquery after health points
expect_changed "$before" "$after" down
# Kept up: a V with another player near goes down instead of dying
# (revive.md), and a downed V is nobody's target.
pcmd god on
cmd npc hostile clear
pcmd revive fresh
pcmd god heal
pause 3
pcmd god off
# ---- (2) the same in melee ----
pquery before health points
mark
pmark
cmd npc threats spawn puppets side Character.rcr_sixthstreet_hooligan_melee1_knife_wa
expect 'threats: 2 hostiles .*by player [0-9]+.s puppet' 10
expect "npc hostile: combat target player [0-9]+'s puppet" 20
# As they close in (two knife hits put a V down): both games, one moment.
pause 1
cmd npc threats facing
pcmd npc threats facing
expect 'threats: facing done, 2 hostile\(s\): [0-9] face our V, [12] face player [0-9]+' 5
expect_partner 'threats: facing done, 2 hostile\(s\): [12] face our V, [0-9] face player [0-9]+' 5
cmd npc threats look
pcmd npc threats look
shotpair pair-combat-melee
expect_partner 'combat: npc hit applied to our V: [0-9.]+ damage' 30
pquery after health points
expect_changed "$before" "$after" down
pcmd god on
cmd npc hostile clear
pcmd revive fresh
pcmd god heal
pause 3
# ---- (3) the reverse: the partner's game runs its gangers (regions), on our V ----
cmd god off
query before health points
mark
pmark
pcmd npc threats spawn puppets side
expect_partner 'threats: 2 hostiles .*by player [0-9]+.s puppet' 10
expect_partner "npc hostile: combat target player [0-9]+'s puppet" 20
expect 'shots: npc [0-9]+.s shot at us fired from its proxy' 20
expect 'shots: npc [0-9]+.s shot hit our V' 20
cmd npc threats facing
pcmd npc threats facing
expect 'threats: facing done, 2 hostile\(s\): 2 face our V, [0-9] face player [0-9]+' 5
expect_partner 'threats: facing done, 2 hostile\(s\): [0-9] face our V, 2 face player [0-9]+' 5
cmd npc threats look
pcmd npc threats look
pause 1
shotpair pair-combat-reverse
query after health points
expect_changed "$before" "$after" down
cmd god on
pcmd npc hostile clear
cmd revive fresh
cmd god heal
pause 2
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
