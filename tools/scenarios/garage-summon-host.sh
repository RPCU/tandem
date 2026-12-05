# Our own summoned car is said from its arrival: driving in on its own (our stream is it), then parked where it stopped; the mock player hears it where our game has it
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-29 (sweep)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --body female
expect 'joined \(player [0-9]+' 30
# The same car summoned while it is out is the engine's false: it honks
# where it stands (AlreadySummoned), and the engine keeps our car out,
# even sent away (garage dismiss, then far off: "our car out before true"
# again, 2026-11-28). Another car of our garage, called as the vehicle
# wheel calls one, is a real arrival.
# Its answer is noted, not kept to: the engine answers false and summons
# all the same (2026-11-28, as Garage.reds says): the car's own lines are
# the verdict.
mark
cmd garage summon other
expect "garage: (summon of our other car $VEHICLE asked \((true|false)\)|no other car of ours to summon)" 10
! since | has 'garage: no other car of ours' ||
  fail "$(since | grep -o 'garage: no other car.*' | tail -1)"
other=$(since | grep -oE "summon of our other car $VEHICLE" | tail -1 | awk '{ print $6 }')
note "summoned: $other ($(since | grep -oE 'asked \((true|false)\), on cooldown (true|false)' | tail -1))"
expect "summons: our ${other//./\\.} is out, (driving in|parked)" 40
expect_peer "player [0-9]+'s summoned car 0x[0-9a-f]+: (driving in|parked)" 10
shot summon-host-arriving
# Arrived (the engine's end of the summon), or stopped on its way and
# parked where it stands (a summoned car can stick there en route, the
# engine never ending it: 41 m off, 2026-11-28): either way parked, said.
expect "summons: our ${other//./\\.} (is out, parked, arrived|stopped on its way)" 60
note "$(since | grep -oE "summons: our ${other//./\\.} (is out, parked, arrived|stopped on its way)[^)]*" | tail -1)"
expect_peer "player [0-9]+'s summoned car 0x[0-9a-f]+: parked" 10
# Where our game has it, and where the mock player heard it stands.
await_value ours != none 12 summons ours
heard=$(grep -E "player [0-9]+'s summoned car 0x[0-9a-f]+: parked at" "$peer_log" | tail -1 |
  sed -E 's/.*at \(([-0-9.]+), ([-0-9.]+), ([-0-9.]+)\).*/\1 \2 \3/')
[ -n "$heard" ] || fail "the mock player heard no parked place"
gap=$(awk -v a="$ours" -v b="$heard" 'BEGIN { split(a, p, " "); split(b, q, " ");
  printf "%.2f\n", sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2) }')
note "our car $gap m from where the mock player heard it stands"
expect_value "$gap" '<' 1.0
# A car the engine still edges into its spot after its arrival is said
# driving in again (over 1 m from where it was said parked: tandem/summons.hpp
# kMovedFar), then parked where it stands (b32: driving in 0.4 s after its
# arrival, parked 4 s later): asked until it is.
await_report 15 "garage cars: ours $VEHICLE .* said parked" garage cars
shot summon-host-parked
reject 'summons: our car not said'
reject 'watchdog: game thread silent'
