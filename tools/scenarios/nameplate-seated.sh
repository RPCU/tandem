# A seated partner's name: no nameplate of its own near or in the car our V rides in, where it floated down the road; the marker on the car's roof names them, seen from 8 m and from behind it
# shellcheck shell=bash disable=SC2317,SC2154
# save: field
# Trailer takes ride-4 and gunfight (2026-12-23): 2 m above the seat, the name
# stood a metre over the roof, at the road's vanishing point behind the chase
# camera (#1070, core's SeatedPlateHidden).
ensure host
query here position
read -r x y z _ <<<"$here" # (the yaw after it, never into z)
at "$x $y $z -90"          # the car stands 8 m off on +X
cmd coop set nameplates always
expect 'setting: nameplates = always' 10
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --body female --name Panam --drive-speed 0 --drive-radius "${NAMEPLATE_RADIUS:-8}"
expect 'joined \(player [0-9]+' 20
expect 'player [0-9]+: seated in seat_front_left of player [0-9]+.s car' 40
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
# A partner seated near shows no plate: the marker on the car's roof names it
# (core's SeatedPlateHidden). Our V's eyes turned to them first.
pause 2 # settle: the car drawn there
aim_at_partner ours Panam
expect "hud: player $pid.s nameplate left to its car.s marker \((seated near|in our car)\)" 20
await_value over '~' '^plate off, [0-9.]+ m beside and ' 15 nameplate car
# Their car in the picture, them in it: seen from outside, from inside below.
seen=0
[[ $over != *' m beside and '* ]] || seen=$((seen + 1))
# roof_marker: their marker stands over the car, at most 2.5 m beside its middle
# and 0.5 to 3 m over the ground.
roof_marker() {
  mark
  cmd markers
  expect "markers: player $pid \(.*\) on their car at \(" 5
  query car car player "$pid"
  synced
  marker=$(since | sed -nE "s/.*markers: player $pid \(.*\) on their car at \(([-0-9.]+), ([-0-9.]+), ([-0-9.]+)\).*/\1 \2 \3/p" | tail -1)
  read -r off up <<<"$(awk -v m="$marker" -v c="$car" 'BEGIN { split(m, a, " "); split(c, b, " "); printf "%.2f %.2f", sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2), a[3] - b[3] }')"
  note "the marker: $off m from the car's middle, $up m over the ground"
  expect_value "$off" '<=' 2.5
  expect_value "$up" '>=' 0.5
  expect_value "$up" '<=' 3
}
roof_marker
shot nameplate-seated # to look at: "Panam 8M" over the roof
# In the same car, from behind it: no name of its own, the marker on the car.
cmd vehicle ride
expect "vehicle ride: in player [0-9]+'s car, seat seat_front_right" 10
await_value vstate = 3 15 vstate # (in its seat: a camera asked for before is lost)
cmd vehicle camera medium
pause 2 # settle: the camera behind the car
await_value behind '~' '^plate off, [0-9.]+ m beside and ' 5 nameplate car
[[ $behind != *' m beside and '* ]] || seen=$((seen + 1))
roof_marker
# To look at: the marker on the roof, no name further down the road.
shot nameplate-seated-behind
cmd vehicle unride
expect 'vehicle ride: out' 10
cmd coop set nameplates near
expect 'setting: nameplates = near' 10
[ "$seen" -eq 2 ] || fail "not decided: their car was in the picture in $seen of 2 views"
happened "$seen" "views of a seated partner's car (from outside, from inside)"
reject 'watchdog: game thread silent'
