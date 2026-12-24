# As a guest on the back of the host's bike: our V's eyes are at its own head and nothing of the rider is before them, ahead, at every step of the look to the right, to the left (to the game's own stop, 129 degrees) and down, with a still of each
# shellcheck shell=bash disable=SC2317,SC2154
# vehicles.md, "On the back of a bike": the eyes are where our V's own head
# has them (pillion::EyesToHead), and the rider's body is not before them
# (pillion::EyesFault: "clear"), read off the game's own camera at each look.
# Red on 84b97c026, whose stills were the rider's back: 0.32 m over its seat
# (tests/pillion_test.cpp has those ten places). The bike stands (the
# camera and the bike are read a frame apart: 0.13 m at 8 m/s). BIKE names
# another record (the Kusanagi, the Apollo).
ensure join
peer host --mode drive --drive-radius 4 --drive-speed 0 --drive-seconds 240 --body male --vehicle "${BIKE:-Vehicle.v_sportbike2_arch_player}"
expect 'in the session as player' 30
expect 'player 1: seated in seat_front_left' 30
cmd god on
cmd vehicle ride
expect "vehicle ride: in player 1's car, seat seat_back_left" 10
expect 'pillion: our V holds the rider' 15
expect "pillion: our V's eyes settled: clear; " 5
# look NAME STICK_X STICK_Y SECONDS: the view turned, a still, where the eyes are.
look() {
  if [ "$4" != 0 ]; then
    printf 'limit 10\nstick right %s %s %s\nstick right 0 0\n' "$2" "$3" "$4" >"$out/look.pilot"
    pilot "$out/look.pilot"
  fi
  mark
  cmd vehicle pillion eyes
  shot "pillion-look-$1"
  note "$1: $(since | grep -aoE "our V's eyes now: .*|the rider's body from there: .*" | tr '\n' ' ')"
  expect "pillion: our V's eyes now: clear; .* looking .* degrees to the right" 5
}
look ahead 0 0 0
for n in 1 2 3 4 5; do look "right-$n" 1 0 0.35; done
look back-ahead -1 0 1.75
for n in 1 2 3 4 5; do look "left-$n" -1 0 0.35; done
look ahead-again 1 0 1.75
look down 0 -1 0.6
cmd vehicle unride
expect 'pillion: our V lets go' 10
pause 2 # settle: our V on its feet, its camera its own again
shot pillion-look-afoot
cmd god off
reject 'watchdog: game thread silent'
