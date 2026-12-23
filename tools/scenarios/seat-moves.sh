# A player walks to its car, gets in and later out by the door: its puppet plays the vehicle's own entry and exit, never popping into or out of the seat
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# vehicles.md, "Getting in and out": into a seat it walked to on foot, of a
# car standing still, the puppet is mounted and plays the car's
# OccupantSlots entry (WorkspotGameSystem.MountToVehicle, no slide), its pose
# stream off meanwhile; out by the door, the car's exit, the seat let go
# after. Needs the recorded drive (recordings/play/drive.tplay: the V walks
# to its car, in at 51 s, out at 86 s; tools/scenarios/record-drive.sh records one): the synthetic drive starts seated.
ensure host
play drive --mode drive --body female --drive-seconds 15
if [ "$played" != 1 ]; then
  fail "no recorded drive (tools/game.sh fetch-play drive): the synthetic one starts seated"
fi
# Its car called: the copy is there from the summon on (OwnCar), parked
# before the V walks up; its Seat then takes that copy. A recording made
# before OwnCar was kept (2026-12-21, #932's) has none: the copy spawned
# under the V at its Seat and it popped in. Record again
# (tools/scenarios/record-drive.sh).
expect "summons: player [0-9]+'s $VEHICLE: copy spawned" 120
expect "player [0-9]+: drives $VEHICLE, its parked copy" 60
expect 'player [0-9]+: gets into seat_front_left the engine.s way \([0-9.]+ s, workspot true\)' 30
pause 1 # settle: the screenshot catches the puppet in the car's entry, the door open
shot seat-moves-entry
expect 'player [0-9]+: in its seat seat_front_left \(the engine.s entry over[,)]' 10
reject 'degraded: fallback seat move'
# (Re-seated once on the way as its car's copy spawns: read until it holds.)
await_value seat '~' "^$VEHICLE seat_front_left [0-9]+\$" 5 mounted puppet
expect 'player [0-9]+: gets out of seat_front_left the engine.s way' 600
pause 1 # settle: the screenshot catches the car's exit
shot seat-moves-exit
expect 'player [0-9]+: out of its seat \(the engine.s exit over\)' 10
expect 'movement controller back' 10
query afoot mounted puppet
expect_value "$afoot" = none
reject 'watchdog: game thread silent'
