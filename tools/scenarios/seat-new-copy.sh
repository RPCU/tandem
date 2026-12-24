# Twenty times over, a partner is at the wheel of a car our game has no copy of: its puppet sits in the driver's seat at once, never in the air beside its car
# shellcheck shell=bash disable=SC2317,SC2154
# carentry-61 (rc-041b, 2026-12-23): mounted on the tick its car's copy came,
# before the copy had its place, the puppet stayed where it stood, 3.4 m off
# its seat, five times "seated again" and left there until it got out. It was
# a race, one first seat in five (13 of 69 in the logs of 2026-12-20 to 23):
# twenty new copies without one "off its seat" line, 1 chance in 70 before
# the fix. SEAT_COPIES sets how many.
ensure host
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
off=0
left=0
seated=0 made=0
copies=${SEAT_COPIES:-20}
for round in $(seq "$copies"); do
  mark
  peer join "$address" --mode drive --body female --drive-seconds 60
  expect 'player [0-9]+: drives [^ ]+, copy spawning' 40
  made=$((made + 1))
  expect 'player [0-9]+: seated in seat_front_left of player [0-9]+.s car' 15
  pause 3 # settle: the seat's check runs 0.3 s after the seat and at each retry: five of them fit
  await_value seat '~' "^$VEHICLE seat_front_left [0-9]+\$" 5 mounted puppet
  synced
  # Seated in this round's own new copy: what the counts below are out of.
  if since | has -E 'player [0-9]+: drives [^ ]+, copy spawning' &&
    since | has -E 'player [0-9]+: seated in seat_front_left of player [0-9]+.s car'; then
    seated=$((seated + 1))
  fi
  n=$(since | grep -cE 'player [0-9]+: [0-9.]+ m off its seat ' || true)
  off=$((off + n))
  left=$((left + $(since | grep -cE 'player [0-9]+: still [0-9.]+ m off its seat ' || true)))
  [ "$n" -eq 0 ] || shot "seat-new-copy-off-$round"
  [ "$round" -ne 1 ] || shot seat-new-copy
  pkill -x tandem-peer || true
  expect 'player [0-9]+: leaving \(seated ' 45
  expect 'player [0-9]+: car left parked' 10
  # (Each round: the next one's mark hides this one's.)
  reject 'watchdog: game thread silent'
  # No copy left for the next one to take.
  cmd vehicle clear
  expect 'vehicle clear: done' 10
done
note "$seated of $copies seated in a new copy: $off \"off its seat\" lines, $left left beside the car"
happened "$made" 'new copies of the car for a driver to be seated in'
[ "$seated" -eq "$copies" ] && [ "$copies" -ge 20 ] || fail "not decided: $seated of $copies seatings in a new copy, 20 needed (none off its seat proves nothing over fewer)"
[ "$left" -eq 0 ] || fail "$left driver(s) of $copies left beside the car"
[ "$off" -eq 0 ] || fail "$off \"off its seat\" line(s) over $copies new copies: a puppet was seated before its car had its place"
reject 'watchdog: game thread silent'
