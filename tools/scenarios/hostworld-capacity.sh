# As a guest in the host's world: cyberware capacity our V gains for good (a capacity shard's saved modifier) comes home with it, once
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c)
# docs/architecture/progression.md, "Save progression" (the boosts: the V's
# own stats the game raises by a saved modifier, set last, by what they
# lack). Before: a shard used in a session was gone at home, its capacity
# with it. A test game never saves (saves = off). Unattended: every check
# is read from the log.
ensure join host_world=on
# Our V as our save has it (hostworld-crash).
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
# An entry of our story whose people stand near us waits until they stream out.
allow_fallback "host entry"
mark
peer host --mode front --body male
expect 'in the session as player' 30
expect 'home: in the host.s world; our V.s record begins' 20
query capacity_before vitem capacity
query shard vitem shard 6
expect_value "$shard" = given
# The record's 5 s write.
pause 8
query capacity_in vitem capacity
expect_changed "$capacity_before" "$capacity_in" +6
mark
pkill -x tandem-peer
expect 'session ended' 60
expect 'save: home: loading our own save' 30
expect 'home: our V.s gains, round [0-9]+: .* 1 boosts' 60
expect 'home: our V.s gains and items are as the session left them' 30
expect 'home: our V.s co-op gains are given and saved' 60
query capacity_back vitem capacity
expect_value "$capacity_back" = "$capacity_in"
reject 'home: [0-9]+ step\(s\) of the session.s gains could not be made'
reject 'watchdog: game thread silent'
# Our V as our save has it again for the next scenario (hostworld-leave).
mark
cmd test reload
expect 'campaign: a world loaded' 120
