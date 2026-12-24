# As a guest in a partner's vehicle that is deleted with our V in it: let out first, on foot, its weapon in its hand a minute later; deleted by the engine alone, our V is brought back to its feet, from its seat and from shooting there, and the game goes on
# shellcheck shell=bash disable=SC2317,SC2154
# vehicles.md, "A vehicle that goes with our V in it" (the crash of
# 2026-12-24: the state left at 3, a weapon drawn, the vehicle camera's read
# of a vehicle that was no more). RECORD names another vehicle (a bike has
# its rider's seat only: pillion-bike-gone).
ensure join
peer host --mode drive --drive-seconds 600 --body male --vehicle "${RECORD:-Vehicle.v_standard25_mahir_supron_player}"
expect 'in the session as player' 30
expect 'player 1: seated in seat_front_left' 30
cmd god on
gone=0 drawn=0
# armed WHAT: our V on its feet, a weapon drawn, then the rest of a minute.
armed() {
  await_value vstate = 0 20 vstate
  await_value afoot = none 5 mounted
  pilot tools/pilot/routines/draw-weapon.pilot
  drawn=$((drawn + 1))
  shot "vehicle-gone-$1"
  pause 50 # the crash came as the weapon was ready: a minute in all
  query vstate vstate
  expect_value "$vstate" = 0
  reject 'watchdog: game thread silent'
}
ride() {
  expect 'player 1: seated in seat_front_left' 60
  cmd vehicle ride
  expect "vehicle ride: in player 1's car, seat seat_" 10
  await_value vstate = 3 15 vstate
}
ride
mark
cmd vehicle gone
expect 'vehicle gone: raw false, our V in a copy of ours true, its state 3' 5
gone=$((gone + 1))
expect 'aboard: the vehicle our V is in goes: our V is let out first' 5
armed deleted
reject 'aboard: our V seated in no vehicle'
reject 'vehicle camera guard: V.s vehicle state changed with no vehicle'
cmd teleport home
pause 3 # settle: the partner's vehicle near again
mark
ride
mark
cmd vehicle gone raw
expect 'vehicle gone: raw true, our V in a copy of ours true, its state 3' 5
gone=$((gone + 1))
expect 'aboard: our V seated in no vehicle \(state 3 ' 30
expect 'aboard: our V is on its feet again \(state 0\)' 15
# (the engine drops it at the world's origin)
cmd teleport home
pause 5 # settle: the ground streams in
armed raw
# The same with its weapon out in the seat (seated combat, 2): bringing V
# back changes that state too with no vehicle under it, where the guard acts.
cmd teleport home
pause 3 # settle: the partner's vehicle near again
mark
ride
cmd wheels draw
await_value vstate = 2 15 vstate
mark
cmd vehicle gone raw
expect 'vehicle gone: raw true, our V in a copy of ours true, its state 2' 5
gone=$((gone + 1))
expect 'aboard: our V is on its feet again \(state 0\)' 30
expect 'vehicle camera guard: V.s vehicle state changed with no vehicle under it' 5
cmd teleport home
pause 5 # settle: the ground streams in
armed combat
happened "$gone" 'vehicles deleted with our V in them'
happened "$drawn" 'weapons drawn on foot after it'
cmd god off
