# As a guest in a partner's vehicle that is deleted with our V in it: let out first, on foot, its weapon in its hand a minute later; deleted by the engine alone, our V is brought back to its feet, from its seat and from shooting there, and the game goes on; the crash's own cause, said on purpose, is stopped by its guard
# shellcheck shell=bash disable=SC2317,SC2154
# vehicles.md, "A vehicle that goes with our V in it" (the crash of
# 2026-12-24: the state left at 3, a weapon drawn, the vehicle camera's read
# of a vehicle that was no more). CAR names another vehicle (a bike has
# its rider's seat only: pillion-bike-gone).
ensure join
peer host --mode drive --drive-radius 12 --drive-speed 0 --drive-seconds 900 --body male --vehicle "${CAR:-Vehicle.v_standard25_mahir_supron_player}"
expect 'in the session as player' 30
expect 'player 1: seated in seat_front_left' 30
cmd god on
# armed WHAT: our V on its feet, a weapon drawn, then the rest of a minute.
armed() {
  await_value vstate = 0 20 vstate
  await_value afoot = none 5 mounted
  pilot tools/pilot/routines/draw-weapon.pilot
  shot "vehicle-gone-$1"
  pause 50 # the crash came as the weapon was ready: a minute in all
  query vstate vstate
  expect_value "$vstate" = 0
  reject 'watchdog: game thread silent'
}
# home: our V at the test field again, whatever loading screens lie between
# (raw, the engine drops it at the world's origin, 2 km off).
home() {
  mark
  cmd teleport home
  expect 'teleport: settled at -91[0-9]' 120
  await_value theirs '~' ' seat_front_left ' 60 mounted puppet
}
ride() {
  # (the partner's next copy may be there before we ask: read, not waited for)
  await_value theirs '~' ' seat_front_left ' 60 mounted puppet
  cmd vehicle ride
  expect "vehicle ride: in player 1's car, seat seat_" 10
  await_value vstate = 3 15 vstate
}
ride
mark
cmd vehicle gone
expect 'vehicle gone: raw false, our V in a copy of ours true, its state 3' 5
expect 'aboard: the vehicle our V is in goes: our V is let out first' 5
note 'happened: 1 vehicle of ours deleted with our V in it'
armed deleted
reject 'aboard: our V seated in no vehicle'
reject 'vehicle camera guard: V.s vehicle state changed with no vehicle'
home
ride
mark
cmd vehicle gone raw
expect 'vehicle gone: raw true, our V in a copy of ours true, its state 3' 5
expect 'aboard: our V seated in no vehicle \(state 3 ' 30
expect 'aboard: our V is on its feet again \(state 0\)' 15
note 'happened: 1 vehicle gone from under a seated V'
home
armed raw
# The same with its weapon out in the seat (seated combat, 2). (The engine
# has put its camera's own mark of combat back by then: the guard has nothing
# to do as V is brought back, seen 2026-12-24.)
home
ride
cmd wheels draw
await_value vstate = 2 15 vstate
mark
cmd vehicle gone raw
expect 'vehicle gone: raw true, our V in a copy of ours true, its state 2' 5
expect 'aboard: our V is on its feet again \(state 0\)' 30
note 'happened: 1 vehicle gone from under a V shooting in it'
home
armed combat
# The crash itself, on purpose, its guard on: seated combat said of a V on
# its feet, with no vehicle to place its camera for (exe+0x26A3FE5).
mark
cmd vehicle vstate 2
expect 'vehicle vstate: 2 said, guard on true' 5
expect 'vehicle camera guard: V.s vehicle state changed with no vehicle under it, [0-9]+ so far' 5
note 'happened: 1 seated combat said of a V in no vehicle'
cmd vehicle vstate 0
expect 'vehicle vstate: 0 said' 5
pause 10 # the game goes on
query vstate vstate
expect_value "$vstate" = 0
reject 'watchdog: game thread silent'
cmd god off
