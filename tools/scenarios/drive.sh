# A player drives a car round V, gets out and walks: copy, seat, parked
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-22 (sweep)
ensure host
# A real drive on real roads, then out of the car (recordings/play/drive.tplay),
# else circles round V.
play drive --mode drive --body female --drive-seconds 15
# The recorded V walks to its car first (drive.tplay: in at 51 s, out at
# 86 s, in again at 99 s): the copy comes when the recording says so. A
# recording that summons the car first gets into that summoned copy, parked
# where it stopped (Seats.reds: "its parked copy"), as right as a new one.
copy='drives [^ ]+, (copy spawning|its parked copy)'
if [ "$played" = 1 ]; then expect "$copy" 120; else expect "$copy" 30; fi
expect 'seated in seat_front_left' 30
# Its getting out is read from its seat on: the walk to the car said "on
# foot" first, and that line was taken for its getting out (07:06, 2026-12-22).
mark
# The puppet is mounted in the copy, at the wheel, as the game holds it.
# (Re-seated once on the way as its car's copy spawns: read until it holds.)
await_value seat '~' "^$VEHICLE seat_front_left [0-9]+\$" 5 mounted puppet
if [ "$played" = 1 ]; then expect 'on foot' 600; else expect 'on foot' 40; fi
expect 'car left parked' 10
expect 'player [0-9]+: stands on foot, our controller on its body' 15
query afoot mounted puppet
expect_value "$afoot" = none
# The copy its driver sat in can be deleted (it crashed while our Mount
# released the car once per mount: engine-knowledge §13.6).
cmd vehicle clear
expect 'vehicle clear: done' 10
pause 8 # settle: the copy's deletion must not stall the game thread (the reject below)
reject 'watchdog: game thread silent'
