# As host: our NPC lies defeated, alive (DefeatedWithRecover, as a fist fight leaves one): said with its health (NpcHealth kNpcDefeated), the guest hears it lie defeated, then get up (npcs.md, "Outcomes")
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure host
# Earlier scenarios may have killed everyone around V: a ganger to defeat.
cmd npc spawn 1
expect 'npc spawn: 1 gangers ahead' 10
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --body female
expect_peer 'in the session' 20
pause 3 # settle: the ganger shared with the guest
cmd npc defeat
expect 'npc defeat: npc [0-9]+ lies defeated' 10
npc=$(since | grep -oE 'npc defeat: npc [0-9]+' | tail -1 | grep -oE '[0-9]+$')
expect "npcs: $npc lies defeated" 10
expect_peer "npc $npc lies defeated, its owner says" 10
await_value shown = down 5 npc "$npc" outcome
# It gets up (or did by itself): said again, heard again.
cmd npc defeat off
expect "npcs: $npc is no longer defeated" 15
expect_peer "npc $npc is up again, its owner says" 10
await_value shown = up 5 npc "$npc" outcome
reject "npcs: $npc (died|knocked out)"
reject 'watchdog: game thread silent'
