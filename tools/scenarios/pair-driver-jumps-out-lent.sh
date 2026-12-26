# Two games: the partner's V (the guest's) drives our car (the host's, lent to it) at 15 m/s with our V beside it and jumps out; our car rolls on on both games, moved by the guest's stream alone
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# A lent car rolls on as its driver's game's, the owner riding in it
# sending nothing for it meanwhile (one stream moves it), since 2026-12-24
# (vehicle-combat.md, "The car rolls on, still ours"). The driver jumps out
# by its exit button (the game's SpeedExitingEvents). Both games record the
# ride (`vehicle ride record`); pictures at 1 s, 3 s and at rest.
ensure host
# Staged from LENT_AT, whose called car stands on a quiet road, along it: on
# jumps-street a queue of traffic stood round ours, and the partner looked at
# another's car ("seat taken", 2026-12-24).
at "${LENT_AT:-test-field}"
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
cmd god on
pcmd god on
# The partner takes the wheel of our standing car (lend: crew, tandem.ini's
# default), then our V gets in beside it. In that order: alone in the
# passenger's seat of a car no partner drove, our V is slid to its free wheel
# by the game (3.7 s after it sat, 2026-12-24 21:20:32), and the seat is taken.
take_car
query wheel0 position
# The road ahead of our car, by its own heading (the AutoDrive takes only V's own car).
ahead=$(awk -v h="$wheel0" -v d="${LENT_WAY:-160}" 'BEGIN { split(h, a, " "); r = a[4] * atan2(1, 1) / 45; printf "%.1f %.1f", a[1] - d * sin(r), a[2] + d * cos(r) }')
{
  echo 'limit 30'
  echo 'needs veh == 1'
  echo 'act exit'
  echo 'until veh == 0 timeout 12'
} >"$out/host-aside.pilot"
pilot "$out/host-aside.pilot"
pause 3 # settle: the engine's way out over, our V on its feet beside its door
query here position
query car summons ours
# 2.8 m from the car on its side away from our V, which would be in the way,
# facing it.
pat "$(awk -v c="$car" -v h="$here" 'BEGIN { split(c, p, " "); split(h, q, " "); dx = p[1] - q[1]; dy = p[2] - q[2]; d = sqrt(dx * dx + dy * dy); if (d < 0.1) { dx = -1; dy = 0; d = 1 }; dx /= d; dy /= d; printf "%.2f %.2f %.2f %.1f", p[1] + dx * 2.8, p[2] + dy * 2.8, q[3] + 0.3, atan2(dx, -dy) * 45 / atan2(1, 1) }')"
pcar=none
for _ in $(seq 1 30); do
  pquery pcar car player 1
  if awk -v a="$car" -v b="$pcar" 'BEGIN { if (split(a, p, " ") < 3 || split(b, q, " ") < 3) exit 1; exit !((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2 < 1) }'; then break; fi
  pcar="none there ($pcar)"
  sleep 1
done
[[ $pcar != none* ]] || fail "not staged: our car (at $car) has no copy in its place on the partner's game within 30 s: $pcar"
pquery pthere position
awk -v a="$here" -v b="$pthere" 'BEGIN { split(a, p, " "); split(b, q, " "); d = q[3] - p[3]; exit !(d < 1.5 && d > -1.5) }' ||
  fail "not staged: the partner stands at $pthere, not at our V's height ($here)"
query free mounted
[ "$free" = none ] || fail "not staged: our V is in a car again ($free), its wheel may be taken"
# (Turned to the car: at eye level the look passes over a low one's roof.)
{
  echo 'limit 40'
  echo 'needs veh == 0'
  echo 'act equip holster'
  echo 'wait 1'
  echo 'act target vehicle 8'
  echo 'check tid != 0'
  echo 'act look target 9'
  echo 'wait 0.8'
  echo 'act mount'
  echo 'until veh == 1 and seat == driver timeout 12'
} >"$out/partner-wheel.pilot"
if ! pgame pilot run "$out/partner-wheel.pilot" >"$out/pilot-partner-wheel.log" 2>&1; then
  if grep -qE 'FAIL at .*(no vehicle in view|tid)' "$out/pilot-partner-wheel.log"; then
    fail "not staged: the partner does not look at our car ($out/pilot-partner-wheel.log)"
  fi
  fail "the partner did not take our car's wheel ($out/pilot-partner-wheel.log)"
fi
await_value hdriver '~' ' seat_front_left ' 30 mounted player "$pid"
{
  echo 'limit 30'
  echo 'needs veh == 0'
  echo 'act mount seat_front_right'
  echo 'until veh == 1 timeout 12'
} >"$out/host-beside.pilot"
pilot "$out/host-beside.pilot"
await_value hseat '~' ' seat_front_right ' 10 mounted
reject 'garage: .*refused'
pause 2 # settle: the seat's entry over before the drive; no line says it
cmd vehicle ride record 30
expect 'vehicle ride record: 30(\.0+)? s, started' 5
pcmd vehicle ride record 30
expect_partner 'vehicle ride record: 30(\.0+)? s, started' 5
mark
pmark
{
  echo 'limit 40'
  echo 'needs veh == 1'
  echo 'calibrate steer'
  echo "drive $ahead speed 16"
  echo 'until speed > 14 timeout 20'
  echo 'press b 0.6'
  echo 'until veh == 0 timeout 12'
} >"$out/driver-jumps.pilot"
pgame pilot run "$out/driver-jumps.pilot" >"$out/pilot-partner-jumps.log" 2>&1 ||
  fail "the partner's pilot did not pass ($out/pilot-partner-jumps.log)"
happened 1 'jump out of our car at 14 m/s, our V aboard' # (the routine's own waits: it had passed)
expect_partner 'wheels: our V left vehicle [0-9]+ the hard way \(kind [0-9]+, [0-9.]+ m/s, it rolls on\)' 5
expect 'wheels: player [0-9]+.s car rolls on with nobody at the wheel' 5
pause 1 # settle: the measurement: the car 1 s after the exit on both screens
shotpair pair-driver-jumps-out-lent-1s
pause 2 # settle: the measurement: 3 s after the exit
# The same place on both games while it rolls (the 45 m of 2026-12-23
# 17:39 fails it): a state's delay at 10 m/s is a metre or two.
car_apart 3s 10 1
shotpair pair-driver-jumps-out-lent-3s
query own mounted
expect_value "$own" '~' ' seat_front_right '
pause 6 # settle: the car at rest on both games before the end
car_apart rest 4 1
shotpair pair-driver-jumps-out-lent-rest
{
  echo 'limit 20'
  echo 'needs veh == 1'
  echo 'act exit'
  echo 'until veh == 0 timeout 12'
} >"$out/host-out.pilot"
pilot "$out/host-out.pilot"
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
