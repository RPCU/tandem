# As a guest in the host's street: cars spawned, teleported from the tick they exist and deleted with their teleport still queued, round after round, then a leave while the host's street copies spawn and go; the game lives (the vehicle teleport guard, engine/puppets.md §13.198: a teleport of a car whose physics are not ready read through null at exe+0x53A742)
# shellcheck shell=bash disable=SC2317,SC2154
ensure join
peer host --mode drive --vehicle Vehicle.v_standard2_archer_hella_player --body female --drive-seconds 120 --traffic 4 --traffic-at 10
expect 'in the session as player' 30
# Our own cars: a body just spawned and one going, teleported each tick.
cmd vehicle churn 10
expect 'vehicle churn: 10 rounds of 4 cars' 10
expect 'vehicle churn: round 1: [1-4] of 4 cars there, deleted with a teleport queued' 30
expect 'vehicle churn: done, 10 rounds, [0-9]+ teleports, [0-9]+ cars deleted with a teleport queued' 120
# The host's street, spawned round us while its driver moves the copies.
expect_peer 'street: 4 cars of .* round player' 45
expect 'street: vehicle [0-9]+ .* spawning at' 15
# The leave deletes every copy, some with a teleport of theirs queued.
cmd coop leave
expect 'coop: left the session' 10
pause 3 # settle: the copies' last queued teleports run after the leave
cmd coop status
expect 'coop: Not in a session' 10
reject 'watchdog: game thread silent'
