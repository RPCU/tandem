# A partner takes their seat from 40 m away, their game behind a loading screen (a respawn, a scene's ride): hidden until a pose of the seat comes, never drawn standing on the car, then in the seat
# shellcheck shell=bash disable=SC2317,SC2154
# gunprobe 75 (2026-12-23): seated from 233 m away, the partner's last pose,
# standing, was drawn through the car's roof for 6 s (#1148, TandemSeats.
# HideLate). The mock player says no pose for LOAD seconds from its seat on.
ensure host
load=10
query here position
read -r x y z <<<"$here"
at "$x $y $z -90" # the car comes 5 m off on +X
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --body female --drive-speed 0 --drive-radius 5 --seat-from 40 --seat-load "$load"
expect 'joined \(player [0-9]+' 20
expect_peer 'seat from afar: on foot 40 m from you' 20
await_value before = shown 12 drawn
expect 'player [0-9]+: seated from [0-9]+ m away: hidden until a pose of the seat comes' 40
query first drawn
expect_value "$first" = hidden
shot seat-from-afar-hidden
# Our V beside them: the mock player shows our V's own pose, seated from now
# on, so the pose that ends the wait is one of a seat.
cmd vehicle ride
expect "vehicle ride: in player [0-9]+'s car, seat seat_front_right" 10
query second drawn
expect_value "$second" = hidden
cmd vehicle camera medium
expect 'player [0-9]+: shown again [0-9.]+ s after \(its pose of the seat\)' $((load + 5))
expect_peer 'seat from afar: loaded, our pose said again' 5
synced
far=$(since | sed -nE 's/.*: seated from ([0-9]+) m away: hidden until.*/\1/p' | tail -1)
hid=$(since | sed -nE 's/.*: shown again ([0-9.]+) s after \(its pose of the seat\).*/\1/p' | tail -1)
note "seated from $far m away, hidden for $hid s of a loading screen of $load s"
happened "$((${far:-0} > 25 ? 1 : 0))" "seats taken from more than 25 m away, their game loading"
# Its seat lands up to some seconds after it was said; a pose from before it
# taken for the seat's would have shown the body at once.
expect_value "$hid" '>' 5
await_value after = shown 5 drawn
query seat mounted puppet
expect_value "$seat" '~' ' seat_front_left [0-9]+$'
pause 2 # settle: the body drawn in the pose it was shown for, our camera behind the car
# To look at: the partner sits at the wheel, nobody stands through the roof.
shot seat-from-afar
cmd vehicle unride
expect 'vehicle ride: out' 10
reject 'watchdog: game thread silent'
