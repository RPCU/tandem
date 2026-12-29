# As host, a partner's car drives into ours at 12 m/s, our V at the wheel: both take the hit as two cars do, on our screen; its V stays in it, and it is on its own game's way again
# shellcheck shell=bash disable=SC2317,SC2154
# vehicle-combat.md, "Two players' cars" (TandemVehicleMoves.Ramming): a car
# that drives was a wall at speed. The mock player's car goes back and forth
# through our V along the raised road (--drive-through, east and west) and
# never stops for a hit; it joins once our V sits in our car.
# RAM_VEHICLE: what it drives (wheels-shove-bike: a bike).
# To look at: wheels-ram-hit: the partner's car knocked off its line, its V
# in it; ours pushed as by a car, not flung away.
ensure host
cmd god on
cmd police off
at jumps-street
take_car
mark
# no ground: --drive-road is the road's height for the mock's car, no spot of ours
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --drive-through --drive-road -918.99,62.84,0.022 --vehicle "${RAM_VEHICLE:-Vehicle.v_standard2_archer_hella_player}" --drive-seconds 60 --body female
expect 'joined \(player [0-9]+' 20
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
expect 'seated in seat_front_left' 40
expect "vehicles: our car hit player $pid's (car|bike): it gives way here \([0-9.]+ m/s\)" 40
shot wheels-ram-hit
pause 5 # settle: led back (at most 4 s once free for 0.6 s), a pass or two more
note "$(since | grep -oE "vehicles: our car hit player .*" | head -4 | tr '\n' ';')"
await_value rider '~' ' seat_front_left ' 10 mounted puppet
happened "$(since | grep -c "vehicles: our car hit player $pid's")" "hits of a partner's driving car and ours"
note "$(since | grep -oE 'our car leaned .*' | tr '\n' ';')"
cmd god off
reject 'vehicle [0-9]+ blows up'
lost=$(since | grep -oE 'vehicle [0-9]+ lost its [A-Za-z0-9_]+ here only' | sort | uniq -c | tr '\n' ';' || true)
note "parts knocked off on our screen alone: ${lost:-none}"
# (Not the engine's "hit something here at": a light bike's figure, 51.6 and 109 m/s
# for a street car it pushed, whose own speed never changed by over 10.5 in a
# step, 2026-12-29.)
reject 'vehicles: our car was thrown'
reject 'the car we hit read'
reject 'watchdog: game thread silent'
