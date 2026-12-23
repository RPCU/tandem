# As a guest riding beside the host in its moving car: the host's puppet put out of the driver's seat and in again, three times, sits in it each time, and our V stays in the passenger's seat
# shellcheck shell=bash disable=SC2317,SC2154
# A driver off its seat was only mounted again in place in the car our V
# rides in, which mostly changed nothing (riderec2-164230, 2026-12-23: 5.8 m
# beside the car for the whole ride): its empty seat had put our V at the
# wheel (2026-11-22). TandemSeats.PassengerSlides refuses that switch now.
ensure join
peer host --mode drive --vehicle Vehicle.v_standard2_archer_hella_player --body female --drive-seconds 120
expect 'in the session as player' 30
expect 'seated in seat_front_left' 60
cmd vehicle ride
expect "vehicle ride: in player [0-9]+'s car, seat seat_front_right" 10
pause 2 # settle: past the seat's first 0.2 s, when the game's switch starts to look
for _ in 1 2 3; do
  mark
  cmd vehicle reseat
  expect 'vehicle reseat: player [0-9]+' 5
  expect 'player [0-9]+: seated in seat_front_left of player [0-9]+.s car' 5
  pause 3 # settle: the seat's check (0.3 s after, then every 2 s) and the game's switch (0.2 s after the seat freed)
  await_value driver '~' ' seat_front_left ' 5 mounted puppet
  query ours mounted
  expect_value "$ours" '~' ' seat_front_right '
  reject 'our seat: [^ ]+ seat_front_left '
  reject 'm off its seat in its car after 5 tries: left there'
done
shot ride-reseat
cmd vehicle unride
expect 'vehicle ride: out' 10
reject 'watchdog: game thread silent'
