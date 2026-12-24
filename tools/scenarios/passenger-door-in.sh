# Our V gets in by the passenger's door while the wheel is free, and ends at the wheel: first its own car, then a partner's car that partner has driven and left
# shellcheck shell=bash disable=SC2317,SC2154
# seats: the game's own way in by the passenger's door is the passenger's
# switch to a free wheel. A passenger who stays when the driver steps out
# (#1117) had lost it in every car a partner had driven: V stayed in the
# passenger's seat for good (rc-041d; mended by passenger-door, 83e731304).
# The first entry is into a car no player drove: it slides over with the
# fault too, and one that does not is the staging's (the door, the pilot).
# The second is the test. (A copy whose driver's door the game holds
# disabled would keep V in the passenger's seat too: a failure of the second
# entry is looked at with our own car driven by a partner, two games, before
# it is called the fault.)
# To look at (passenger-door-in): our V at the wheel of the partner's car.
ensure host
cmd god on
# in_by_passenger [LOOK]: our V asks for the passenger's seat of the car
# before it, with the game's own entry (LOOK: the one it looks at; else the
# one it called).
in_by_passenger() {
  mkdir -p "$out"
  {
    echo 'limit 40'
    echo 'needs veh == 0'
    [ -z "${1:-}" ] || printf '%s\n' 'act equip holster' 'wait 1' 'act target vehicle 8' 'check tid != 0' 'act look target 9' 'wait 0.8'
    echo 'act mount seat_front_right'
    echo 'until veh == 1 timeout 12'
  } >"$out/in-by-passenger.pilot"
  pilot "$out/in-by-passenger.pilot"
}
# beside "X Y Z": our V 3 m from the car there, on its own side, facing it.
beside() {
  local here='' stand
  query here position
  stand=$(awk -v c="$1" -v h="$here" 'BEGIN { split(c, p, " "); split(h, q, " "); dx = q[1] - p[1]; dy = q[2] - p[2]; d = sqrt(dx * dx + dy * dy); if (d < 0.1) { dx = 1; dy = 0; d = 1 }; bx = p[1] + dx / d * 3; by = p[2] + dy / d * 3; printf "%.2f %.2f %.2f %.1f", bx, by, p[3] + 0.3, atan2(bx - p[1], p[2] - by) * 45 / atan2(1, 1) }')
  at "$stand"
}
# ---- its own car, that no player drove ----
pilot tools/pilot/routines/summon-car.pilot
await_report 60 'garage cars: ours [^ ]+ .* said parked' garage cars
query car summons ours
[ "$car" != none ] || fail "our V's car is not in its world"
beside "$car"
in_by_passenger
await_value own '~' ' seat_front_left ' 15 mounted
pilot tools/pilot/routines/leave-car.pilot
# ---- a partner's car, driven by it and left ----
# (80 m on: our own car, called, would be the pilot's within 15 m.)
at "$(spot test-field | awk '{ print $1 + 80, $2, $3, 0 }')"
mark
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --body female --lend crew --drive-seconds 15
expect 'joined \(player [0-9]+' 20
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
expect "player $pid: seated in seat_front_left of player $pid.s car" 40
# (It steps out of a rolling car: on foot at once, no exit of the engine's.)
expect "player $pid: car left parked" 40
pause 3 # settle: the wheel free before our V begins: a partner at it then, or on its way out, keeps our V a passenger on purpose
query car car player "$pid"
[ "$car" != none ] || fail "player $pid's car is not in our world"
beside "$car"
staged
in_by_passenger look
happened 1 "entry by the passenger door of the partner's free car" # (the routine's own waits: it had passed)
query first mounted
expect_value "${first##* }" != "${own##* }"
await_value theirs '~' ' seat_front_left ' 15 mounted
expect_value "${theirs##* }" = "${first##* }"
reject 'garage: .*car refused'
shot passenger-door-in
pilot tools/pilot/routines/leave-car.pilot
cmd god off
reject 'watchdog: game thread silent'
