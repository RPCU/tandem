# Two games: the partner a calm passenger in our parked car, our V outside by the driver's window looking in: on our screen the partner's hands lie in its lap, never on a wheel that is not there (F28: a still to look at)
# shellcheck shell=bash disable=SC2154
# needs two games
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
cmd god on
pcmd god on
cmd police off
pcmd police off
take_car
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_(front_right|back_left|back_right)" 10
await_value seated '~' ' seat_(front_right|back_left|back_right) ' 15 mounted player "$pid"
pause 2 # settle: the seat's entry animation ends; no line says it
mkdir -p "$out"
{
  echo 'limit 20'
  echo 'needs veh == 1'
  echo 'act exit'
  echo 'until veh == 0 timeout 12'
} >"$out/host-out.pilot"
pilot "$out/host-out.pilot"
pause 2 # settle: out of the car
query here position
pquery there position
# A step back from the door on the line to the partner, facing it
spot=$(awk -v o="$here" -v p="$there" 'BEGIN { split(o, a, " "); split(p, b, " "); dx = b[1] - a[1]; dy = b[2] - a[2]; d = sqrt(dx * dx + dy * dy); if (d < 0.1) d = 0.1; printf "%.2f %.2f %.2f %.1f", a[1] - 0.8 * dx / d, a[2] - 0.8 * dy / d, a[3], atan2(-dx, dy) * 180 / 3.14159265 }')
at "$spot"
pause 3 # settle: the camera behind our V's eyes, the partner seated still
shotpair pair-passenger-hands
magick "$out/pair-passenger-hands.png" -gravity center -crop 40%x60%+0+0 +repage -resize 200% "$out/pair-passenger-hands-close.png" || note "no close-up"
query seated mounted player "$pid"
note "the partner seated: $seated"
pcmd vehicle unride
expect_partner 'vehicle ride: out' 10
happened 1 "a still of the partner seated calm in our parked car, seen from outside"
