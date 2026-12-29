# As a guest in the host's world: weapons handed to a security locker stay our V's in its record, taken back they are ours again, and the trip home neither loses nor doubles them
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# docs/architecture/progression.md, "Not carried" (security lockers:
# VRecord.reds LockerUsed, the wrap of SecurityLocker.OnUseSecurityLocker).
# Before: handed in, they were gone at home when the session ended first.
# The locker is used as its interaction would (test query vitem locker: the
# locker's own action queued to its device state). Where: a club's or a
# venue's security locker 1 to 3 m from V (find_spot locker), searched
# from the `clouds-locker` fixture (Clouds' weapons check, a journal pin)
# and the pins nearest it: none of the other fixtures, nor the 16 pins
# nearest them, had one (2026-12-21); the spot found is kept. A test
# game never saves (saves = off). Unattended: every check is read from the log.
ensure join host_world=on
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
allow_fallback "host entry"
# shellcheck disable=SC2034 # (find_spot's)
SPOT_FROM=$(spot clouds-locker | awk '{ print $1, $2, $3 }')
find_spot locker 1 3
mark
peer host --mode front --body male
expect 'in the session as player' 30
expect 'home: in the host.s world; our V.s record begins' 20
query before vitem weapons
expect_value "$before" '>' 0
# Handed in: out of our V's inventory, still our V's in its record.
query used vitem locker
expect_value "$used" = deposit
expect 'v record: our weapons go to security locker [0-9a-f]+: still our V.s in its record' 10
pause 2
query in vitem weapons
expect_changed "$before" "$in" down
# Taken back: ours again, as many as before.
query back vitem locker
expect_value "$back" = retrieve
pause 2
query taken vitem weapons
expect_value "$taken" = "$before"
# Our own, back: no gift of our iconics to every player (loot.md; thirteen
# went out here on 2026-12-25).
reject 'loot: we got .*: every player gets it'
# Handed in again, and the session ends with them in the locker.
query again vitem locker
expect_value "$again" = deposit
pause 8 # the record's 5 s write
mark
pkill -x tandem-peer
expect 'session ended' 60
expect 'save: home: loading our own save' 30
expect 'campaign: a world loaded' 120
# The record set back, its rounds to their end (a second each, 7 at most): a
# step that could not be made is said only then, after the 10 s this waited,
# and was the next scenario's to find (hostworld-record-taken, 2026-12-27).
expect 'home: (our V.s gains and items are as the session left them|[0-9]+ step\(s\) of the session.s gains could not be made)' 60
expect 'home: a save holds our V.s co-op gains: the record is applied' 30
query home vitem weapons
expect_value "$home" = "$before"
reject 'home: [0-9]+ step\(s\) of the session.s gains could not be made'
reject 'watchdog: game thread silent'
# Our V as our save has it again for the next scenario.
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60 # (till here it ends in a loading screen: a crash in it would pass)
