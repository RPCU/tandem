# Two games: the Chimera (q302) fought by the partner: the host's boss, attacking the partner, with the same phase, bar, broken weak spot and death on both screens
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# needs two games
# BOSS_RECORD: another Character record (or kind:boss|chimera|cerberus,
# name:PART, as `boss spawn` takes it); default kind:chimera.
# To look at: the tank's heat sinks and plates the same on both screens, its stomp shaking both cameras near it, the boss bar on both.
# The partner 12 m from its middle, clear of its body (3 m was inside it:
# thrown out, 13 m off; boss_fight).
BOSS_NEAR=${BOSS_NEAR:-12.0}
boss_fight "${BOSS_RECORD:-kind:chimera}" boss-chimera
