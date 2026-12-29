# Two games, each V at the wheel of its own car: the host's drives into the guest's standing one at about 4 m/s; both cars and both Vs keep their health on their own games, and nobody is told of a crash as a hit
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# vehicle-combat.md, "Two players' cars": our game takes a partner's V in the
# copy of its car for an NPC aboard and gives it an NPC's crash damage
# (Attacks.NPCCarInCollision); told as our hit, 6410 health points blew a
# partner's bike up at 7.4 m/s (wheels-shove-bike 2026-12-27).
# To look at: pair-cars-4: the two cars nose to side, whole, on both screens.
TOUCH_SPEED=${TOUCH_SPEED:-4} # pair-cars-ram: 9
ensure host
# Ours into its car first, then the guest up the road from it: placed from
# the lane's fixture, the two cars stood 50 m apart the wrong way round, ours by
# the parapet (2026-12-29).
at jumps-street
take_car
query from_at position
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
cmd police off
pcmd police off
# (A called car comes to a spot of the game's own, 35 to 45 m down the road from V,
# or beside it: with V 45 m from our car it came beside ours, 5 to 19 m off, in most
# tries. With V 85 m off either place will do; it takes the car where it stands.)
pat "$(awk '{ printf "%.2f 1907.55 %.2f -90", $1 + 85, 62.84 + 0.022 * ($1 + 85 + 918.99) + 0.3 }' <<<"$from_at")"
TAKE_CAR_FAR=60 take_car partner
await_value driver '~' ' seat_front_left ' 30 mounted player "$pid"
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
[ "$gap" -ge 25 ] && [ "$gap" -le 150 ] || fail "staging: the two cars stand $gap m apart, wanted 25 to 150"
pquery stands0 position
{
  echo 'limit 60'
  echo 'needs veh == 1'
  # (As wheels-shove: outside `drive` the pilot has no pedals and `drive` stops
  # 6 m short, so onto its line first, then to a goal 15 m beyond.)
  awk -v a="$from_at" -v b="$stood" -v v="$TOUCH_SPEED" 'BEGIN { split(a, p, " "); split(b, q, " "); dx = q[1] - p[1]; dy = q[2] - p[2]; d = sqrt(dx * dx + dy * dy) + 0.01; dx /= d; dy /= d
    printf "drive %.2f %.2f within 3 speed 6\ndrive %.2f %.2f speed %s timeout 25\n", q[1] - (v > 6 ? 22 : 14) * dx, q[2] - (v > 6 ? 22 : 14) * dy, q[1] + 15 * dx, q[2] + 15 * dy, v }'
} >"$out/touch.pilot"
pmark
$game pilot run "$out/touch.pilot" >"$out/pilot-touch.log" 2>&1 &
drives=$!
ours0=$(car_health ours)
mark
expect "wheels: our car pushed player $pid's car at [0-9.]+ m/s" 65
# Stopped there: it drove on, stood across the lanes 140 m from the guest, and
# the guest's traffic was put into it (2026-12-27).
$game pilot stop >/dev/null 2>&1 || true
wait "$drives" || true
shotpair "pair-cars-$TOUCH_SPEED"
pause 4 # settle: a hit told, and its answer, come within a second
note "touches: $(since | grep -aoE "our car pushed player [0-9]+'s car at [0-9.]+ m/s" | grep -oE '[0-9.]+ m/s' | tr '\n' ' ')"
# A ram is one on both games: it gives way here, and the guest's real car, on
# its own game, is pushed and moves; then both have it in one place.
if [ "$TOUCH_SPEED" -ge 7 ]; then
  metres() { awk -v a="$1" -v b="$2" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.2f", sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }'; }
  expect "vehicles: our car hit player $pid's car: it gives way here" 5
  pause 4 # settle: led back to where its own game has it
  # What the guest's own car got: about what its copy got on our screen, once, and
  # never faster than ours came (it left at 14.7 m/s from one that came at 9.4, its
  # copy at 5.5; at 8.2 from 7.5, its copy at 4.2: 2026-12-29). Both by the
  # frames of the hit; the guest's by the read 0.1 s after the touch too.
  most() { sort -g | tail -1; }
  came=$(since | grep -aoE "after it touched player $pid's, at [0-9.]+ m/s" | grep -oE '[0-9.]+ m/s' | grep -oE '^[0-9.]+' | most)
  copy=$(since | grep -aoE 'hit frame: physics state [0-9]+, it goes [0-9.]+' | grep -oE '[0-9.]+$' | most)
  got=$({
    psince | grep -aoE 'hit frame: .* ours [0-9.]+ ?' | grep -oE '[0-9.]+ ?$'
    psince | grep -aoE 'near frame: .* ours [0-9.]+,' | grep -oE '[0-9.]+,$' | tr -d ,
    psince | grep -aE "after it touched player 1's" | grep -oE '[0-9.]+ m/s left' | grep -oE '^[0-9.]+'
  } | most)
  note "the hit: ours came at ${came:-?} m/s, the copy left at ${copy:-?}, the guest's own car at ${got:-?}; the guest's game: $(psince | grep -aoE "(our car was pushed: its speed changed by [0-9.]+|player 1's car pushed ours|our car hit player 1's car)" | head -4 | tr '\n' ';')"
  [ -n "$came" ] && [ -n "$copy" ] && [ -n "$got" ] || fail "the hit is not read on both games: came '$came', its copy '$copy', the guest's car '$got'"
  expect_value "$got" '>=' 1
  expect_value "$got" '<=' "$came"
  expect_value "$got" '<=' "$(awk -v c="$copy" 'BEGIN { print c + 3 }')"
  # Hit by our copy's own weight, by the push our game told, or by both within the
  # bounds above (what is missing of a push is told: BumpLedger).
  if ! psince | has "vehicles: our car hit player 1's car"; then
    expect_partner "wheels: player 1's car pushed ours" 1
  fi
  # Led there in our sight, no jump of it (4.0 and 2.6 m, 2026-12-29).
  # (The guest's car: a street car we met on the way is its own game's to drive off.)
  puts=$(since | grep -aE "the car we hit is put back, .*\(player $pid's" | grep -aoE 'put back, [0-9.]+' | grep -oE '[0-9.]+$' | most)
  expect_value "${puts:-0}" '<=' 1
  pquery stands1 position
  query seen_at car player "$pid"
  query ours_at position
  note "the guest's car: moved $(metres "$stands0" "$stands1") m on its own game; the host has it $(metres "$stands1" "$seen_at") m from there, its own car $(metres "$ours_at" "$stands1") m off"
  expect_value "$(metres "$stands0" "$stands1")" '>=' 0.3
  # (Ours in its place: it waits until that is free, IsClear's 5.5 m.)
  if awk -v d="$(metres "$ours_at" "$stands1")" 'BEGIN { exit !(d > 5.5) }'; then
    expect_value "$(metres "$stands1" "$seen_at")" '<=' 1
  fi
  reject 'vehicles: our car was thrown'
  reject_partner 'vehicles: our car was thrown'
fi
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
# A bump at a walking pace costs a car next to nothing; a ram some, never the car.
least() { awk -v h="$1" -v v="$TOUCH_SPEED" 'BEGIN { printf "%.3f", h - (v < 7 ? 0.1 : 0.4) }'; }
expect_value "$ours1" '>=' "$(least "$ours0")"
expect_value "$theirs1" '>=' "$(least "$theirs0")"
tenth_off() { awk -v h="$1" 'BEGIN { printf "%.1f", h * 0.9 }'; }
expect_value "$v1" '>=' "$(tenth_off "$v0")"
expect_value "$pv1" '>=' "$(tenth_off "$pv0")"
cmd police on
pcmd police on
