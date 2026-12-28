# Two games, each V at the wheel of its own car: the host's drives into the guest's standing one at about 4 m/s; both cars and both Vs keep their health on their own games, and nobody is told of a crash as a hit
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# vehicle-combat.md, "Two players' cars": our game takes a partner's V in the
# copy of its car for an NPC aboard and gives it an NPC's crash damage
# (Attacks.NPCCarInCollision); told as our hit, 6410 health points blew a
# partner's bike up at 7.4 m/s (wheels-shove-bike 2026-12-27).
# To look at: pair-cars-touch: the two cars nose to side, whole, on both screens.
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
cmd police off
pcmd police off
# The guest 40 m up the street, straight for 300 m there (pair-driver-jumps-out-guest).
pat "$(spot jumps-street | awk '{ a = $4 * atan2(1, 1) / 45; printf "%.2f %.2f %.2f %s", $1 - 40 * sin(a), $2 + 40 * cos(a), $3, $4 }')"
take_car partner
await_value driver '~' ' seat_front_left ' 30 mounted player "$pid"
# (Ours there last, and into its car at once: waiting 35 s on the road, our V
# was carried off by a street car, 507 m on, 2026-12-27.)
at jumps-street
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
# car_health ours|partner: how whole that game says its own car is, 0 to 1.
car_health() {
  local line='wheels: our car (Vehicle\.|<TDBID:)[^ ]* \(health [0-9.]+'
  if [ "$1" = partner ]; then
    pmark
    pcmd wheels
    expect_partner "$line" 10 >&2
    psince | grep -aoE "$line" | tail -1 | grep -oE '[0-9.]+$'
  else
    mark
    cmd wheels
    expect "$line" 10 >&2
    since | grep -aoE "$line" | tail -1 | grep -oE '[0-9.]+$'
  fi
}
theirs0=$(car_health partner)
query v0 health
pquery pv0 health
query stood car player "$pid"
query from_at position
gap=$(awk -v a="$from_at" -v b="$stood" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.0f", sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }')
note "our car $gap m from the guest's"
expect_value "$gap" '<=' 150
{
  echo 'limit 60'
  echo 'needs veh == 1'
  echo 'calibrate steer'
  # (As wheels-shove: outside `drive` the pilot has no pedals and `drive` stops
  # 6 m short, so onto its line first, then to a goal 15 m beyond.)
  awk -v a="$from_at" -v b="$stood" 'BEGIN { split(a, p, " "); split(b, q, " "); dx = q[1] - p[1]; dy = q[2] - p[2]; d = sqrt(dx * dx + dy * dy) + 0.01; dx /= d; dy /= d
    printf "drive %.2f %.2f within 3 speed 6\ndrive %.2f %.2f speed 4 timeout 25\n", q[1] - 14 * dx, q[2] - 14 * dy, q[1] + 15 * dx, q[2] + 15 * dy }'
} >"$out/touch.pilot"
{
  echo 'limit 8'
  echo 'needs veh == 1'
  echo 'trigger lt 1 3'
} >"$out/stop.pilot"
pmark
$game pilot run "$out/touch.pilot" >"$out/pilot-touch.log" 2>&1 &
drives=$!
# (The steering's calibration drives round at 9 m/s, and took our car into the
# parapet, 0.14 of its health, 2026-12-27: its health is read after that.)
for _ in $(seq 1 40); do
  grep -q 'ok: calibrate steer' "$out/pilot-touch.log" && break
  sleep 0.5
done
grep -q 'ok: calibrate steer' "$out/pilot-touch.log" || fail "the pilot did not calibrate ($out/pilot-touch.log)"
ours0=$(car_health ours)
mark
expect "wheels: our car pushed player $pid's car at [0-9.]+ m/s" 65
# Stopped there: it drove on, stood across the lanes 140 m from the guest, and
# the guest's traffic was put into it (2026-12-27).
$game pilot stop >/dev/null 2>&1 || true
wait "$drives" || true
$game pilot run "$out/stop.pilot" >"$out/pilot-stop.log" 2>&1 || true
shotpair pair-cars-touch
pause 4 # settle: a hit told, and its answer, come within a second
note "touches: $(since | grep -aoE "our car pushed player [0-9]+'s car at [0-9.]+ m/s" | grep -oE '[0-9.]+ m/s' | tr '\n' ' ')"
# (Before the healths are asked: car_health marks the logs anew.)
reject "outcomes: our hit \(type 0\) on player $pid's puppet"
reject_partner 'wheels: player 1 hit vehicle [0-9]+ for [1-9]'
reject 'wheels: vehicle [0-9]+ blows up'
reject_partner 'wheels: vehicle [0-9]+ blows up'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
query v1 health
pquery pv1 health
ours1=$(car_health ours)
theirs1=$(car_health partner)
note "each by its own game: the host's car $ours0 -> $ours1, its V $v0 -> $v1; the guest's car $theirs0 -> $theirs1, its V $pv0 -> $pv1"
# A bump at a walking pace costs a car next to nothing.
least() { awk -v h="$1" 'BEGIN { printf "%.3f", h - 0.1 }'; }
expect_value "$ours1" '>=' "$(least "$ours0")"
expect_value "$theirs1" '>=' "$(least "$theirs0")"
tenth_off() { awk -v h="$1" 'BEGIN { printf "%.1f", h * 0.9 }'; }
expect_value "$v1" '>=' "$(tenth_off "$v0")"
expect_value "$pv1" '>=' "$(tenth_off "$pv0")"
cmd police on
pcmd police on
