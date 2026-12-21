# As a guest in the host's street: cars spawned, teleported every tick from the tick they exist and deleted in the tick of a teleport, round after round, then a leave while the host's street copies spawn and go; our teleports wait for a body's physics and our deletions for a queued teleport, so the vehicle teleport guard skips nothing and the game lives (engine/puppets.md §13.198: such a teleport read through null at exe+0x53A742)
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instance c)
# The churned cars break a physical destruction node at the save's spot
# (node 6d259b3d75478a61, 12 pieces, 2026-12-20): its pieces, held to the
# host's word, keep their collisions (their level's filter, a body's level
# not read: props.md, "Held"), as in police-host-cars. Not this test's
# subject.
allow_fallback "prop held colliding"
ensure join
peer host --mode drive --vehicle Vehicle.v_standard2_archer_hella_player --body female --drive-seconds 120 --traffic 4 --traffic-at 10
expect 'in the session as player' 30
# Our own cars: bodies just spawned and bodies going, teleported each tick.
cmd vehicle churn 10
expect 'vehicle churn: 10 rounds of 4 cars' 10
expect 'vehicle churn: round 1: [1-4] of 4 cars teleported this tick, deleted in it' 30
expect 'vehicle churn: done, 10 rounds, [0-9]+ teleports, [0-9]+ waited for physics, [0-9]+ cars deleted in the tick of a teleport' 120
# The host's street, spawned round us while its driver moves the copies.
expect_peer 'street: 4 cars of .* round player' 45
expect 'street: vehicle [0-9]+ .* spawning at' 15
# The leave deletes every copy, some with a teleport of ours just queued.
cmd coop leave
expect 'coop: left the session' 10
pause 3 # settle: the copies' deletions wait for their queued teleports
cmd coop status
expect 'coop: Not in a session' 10
# Nothing of ours reached the guard.
reject 'vehicle teleport guard: [0-9]+ teleports'
reject 'watchdog: game thread silent'
