# As a guest on the back of the host's bike: a still ahead, then every step of the look to the right, to the left and down, each with where our V's eyes are on the bike: no collar, no neck, no rider's jacket before the eyes
# shellcheck shell=bash disable=SC2317,SC2154
# vehicles.md, "On the back of a bike": the first-person camera moves with
# V's head as it sits upright (TandemPillion.Eyes). The stills are for the
# eye; the log's degrees say which look each one is. BIKE names another
# record (the Kusanagi, the Apollo).
ensure join
peer host --mode drive --drive-radius 60 --drive-seconds 240 --body male --vehicle "${BIKE:-Vehicle.v_sportbike2_arch_player}"
expect 'in the session as player' 30
expect 'player 1: seated in seat_front_left' 30
cmd god on
cmd vehicle ride
expect "vehicle ride: in player 1's car, seat seat_back_left" 10
expect 'pillion: our V holds the rider' 15
expect "pillion: our V's eyes moved: " 5
# look NAME STICK_X STICK_Y SECONDS: the view turned, a still, where the eyes are.
look() {
  if [ "$4" != 0 ]; then
    printf 'limit 10\nstick right %s %s %s\nstick right 0 0\n' "$2" "$3" "$4" >"$out/look.pilot"
    pilot "$out/look.pilot"
  fi
  mark
  cmd vehicle pillion eyes
  expect "pillion: our V's eyes now: .* looking .* degrees to the right" 5
  shot "pillion-look-$1"
}
look ahead 0 0 0
for n in 1 2 3 4; do look "right-$n" 1 0 0.35; done
look back-ahead -1 0 1.4
for n in 1 2 3 4; do look "left-$n" -1 0 0.35; done
look ahead-again 1 0 1.4
look down 0 -1 0.6
note "the looks, in degrees: $(grep -ohE 'looking [-0-9.]+ degrees to the right, [-0-9.]+ up' <<<"$(since)" | tail -1)"
cmd vehicle unride
expect 'pillion: our V lets go' 10
pause 2 # settle: our V on its feet, its camera its own again
shot pillion-look-afoot
cmd god off
reject 'watchdog: game thread silent'
