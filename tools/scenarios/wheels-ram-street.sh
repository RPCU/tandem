# As a guest, a street car the host's game runs drives into our standing car at 8 m/s: it gives way on our screen, the push is told to the host's game, and it is on its own way again
# shellcheck shell=bash disable=SC2317,SC2154
# traffic.md, "A ram" (TandemVehicleMoves.Ramming, RamTold). The mock host's
# car goes back and forth through our V along the raised road by the test
# field and never stops for a push (--street-through). (Our car driven at a
# parked one ran into a heap of rubbish, 2026-12-27.)
# To look at: wheels-ram-street-hit: the street car knocked off its line, ours
# pushed as by a car.
ensure join
cmd god on
at jumps-street
# (A V in a car is held from joining: it joins, then takes its car; the street
# car comes 90 s after, aimed at where our V sits then.)
host_world - --mode idle --body female --traffic 1 --parked-east 25 --street-through --traffic-at 90
expect 'in the session as player' 30
take_car
mark
expect_peer 'street: 1 cars of .* round player' 100
expect 'vehicles: our car hit vehicle [0-9]+: it gives way here \([0-9.]+ m/s\)' 60
shot wheels-ram-street-hit
pause 5 # settle: led back (at most 4 s once free for 0.6 s), a pass or two more
note "$(since | grep -oE 'vehicles: our car hit vehicle .*' | head -4 | tr '\n' ';')"
happened "$(since | grep -c 'vehicles: our car hit vehicle')" "hits of the host's street car and ours"
cmd god off
reject 'vehicle [0-9]+ blows up'
lost=$(since | grep -oE 'vehicle [0-9]+ lost its [A-Za-z0-9_]+ here only' | sort | uniq -c | tr '\n' ';' || true)
note "parts knocked off on our screen alone: ${lost:-none}"
reject 'hit something here at ([6-9][0-9]|[0-9]{3,})\.'
reject 'the car we hit read'
reject 'watchdog: game thread silent'
