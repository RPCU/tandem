# As a guest, the pilot's real V grabs one of the host's NPCs and goes down with it in its arms: the grapple's end with no state of its own reaches the host as a let-go
# needs the pilot
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# shellcheck shell=bash disable=SC2317
# stealth.md (takedowns): TakedownUtils.CleanUpGrappleState queues a let-go
# (OurLetGo), sent only if our V still holds the NPC on the tick. By reading
# (2026-12-13), never run: the owner kept the NPC in our puppet's arms until
# our game left. The mock host revives our V (--revive).
ensure join
host_world recordings/npcs.rec --mode idle --body male --revive 3
expect 'in the session as player' 30
expect 'puppet 6[0-9]{4}: controller handed to the engine' 30
mark
pilot grab-letgo
# The grab, asked of the host and taken.
expect 'takedowns: our grab on [0-9]+ sent to the host' 5
expect_peer 'npc [0-9]+: player [0-9]+ asks action 1: accepted' 10
# Downed with the NPC in its arms: the clean-up's let-go, a release.
expect 'revive: our V is down' 10
expect 'takedowns: our release on [0-9]+ sent to the host' 10
expect_peer 'npc [0-9]+: player [0-9]+ asks action 2: accepted' 10
# The owner's word back: nobody holds it (NpcHold released).
expect 'takedowns: [0-9]+ released' 10
cmd takedown list
expect 'takedowns: 0 held' 5
reject 'watchdog: game thread silent'
