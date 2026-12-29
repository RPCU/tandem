# As host, at the wheel of our standing car: a partner's bike rides close past its side at 12 m/s, both ways; it keeps its way on our screen, never let go, never put on by a jump, and our car is not touched
# shellcheck shell=bash disable=SC2317,SC2154
# vehicle-combat.md, "Two players' cars". Taken for a car, the bike counted as
# about to be hit, was let go, stopped, and was put on 12 m a second later
# (wheels-copy-jumps, 13 passes of 13, 2026-12-28). The mock player's bike goes
# back and forth 1.8 m beside our V along the road (--drive-beside), clear of
# our car as long as that stands along the road: across it by 33 to 47 degrees, as an
# earlier scenario had left it, each pass was a real hit (every red run of 2026-12-29;
# along it, the green ones).
# To look at: wheels-pass-by: our car as it stood, the bike beside it or gone by.
ensure host
cmd god on
cmd police off
at jumps-street
# (Another one than the last scenario left, called: it comes along the road.)
TAKE_CAR_FAR=0 take_car
mark
# no ground: --drive-road is the road's height for the mock's bike, no spot of ours
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --drive-through --drive-beside 1.8 --drive-road -918.99,62.84,0.022 --vehicle Vehicle.v_sportbike2_arch_player --drive-seconds 90 --body female
expect 'joined \(player [0-9]+' 20
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
expect 'seated in seat_front_left' 40
pause 10 # settle: its first turns: it aims at where it first heard our V, 67 m off, then at where V is, a jump of its word (2026-12-29)
# (Our V's yaw is its car's once it sits: read as it got in, it faced the door.)
query placed position
askew=$(awk '{ a = $4 + 90; a = a < 0 ? -a : a; while (a > 90) a = a > 180 ? a - 180 : 180 - a; printf "%.1f", a }' <<<"$placed")
awk -v a="$askew" 'BEGIN { exit !(a <= 10) }' || fail "staging: our car stands $askew degrees off the road"
mark
# The street drives into a car that stands in its lane (moved 2.1 and 5.4 m,
# 2026-12-29): how far ours moved is judged over 10 s in which no car of the street
# touched it, one of four; the bike is, over all of them.
street='our car leaned .* after it touched (a car of our game|another game.s street car)'
quiet=
for ((window = 1; window <= 4; window++)); do
  touched=$(since | grep -cE "$street" || true)
  query stood position
  pause 10 # measure: time-based: some two passes of 4 s
  query stands position
  moved=$(awk -v a="$stood" -v b="$stands" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.2f", sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }')
  pause 2 # settle: a touch is told 1.5 s after it
  if [ "$(since | grep -cE "$street" || true)" = "$touched" ]; then
    quiet=$window
    break
  fi
  note "window $window: the street touched our car, moved $moved m: again"
done
shot wheels-pass-by
[ -n "$quiet" ] || fail "staging: the street touched our car in each of four windows"
note "our car moved $moved m in window $quiet, no street car at it"
expect_value "$moved" '<=' 0.5
await_value rider '~' ' seat_front_left ' 10 mounted player "$pid"
reject 'vehicles: (our car missed the one|the car we hit is)'
reject 'vehicles: body [0-9]+ [0-9.]+ m from its place: teleported'
reject 'vehicles: our car hit player'
cmd god off
reject 'watchdog: game thread silent'
