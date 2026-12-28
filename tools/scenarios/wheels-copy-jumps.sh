# As host, at the wheel of our standing car: a partner's bike rides through it and its owner's word jumps each time it turns; our car is pushed by its speed at most, never thrown or wrecked
# shellcheck shell=bash disable=SC2317,SC2154
# vehicles.md, "A copy beside us". The mock player's bike goes back and forth
# through our V at 12 m/s (--drive-through) and stops for nothing; each time it
# turns it aims at where our V is by then, so its place jumps by as far as our
# car was pushed (17 to 24 m). The copy, touching our car, hit it with that
# way as its speed: 433 m/s (wheels-shove-bike 2026-12-27). With the ramming on or off.
# Judged by our car's own speed, frame by frame (TandemVehicleMoves.WatchOurs),
# against what two vehicles that meet can give (beside::Thrown). The engine's
# bump figure is what a free body of the bike's mass would have taken: 32.5 m/s
# for a touch that changed our car by 6.6 (its recording, 2026-12-27).
# To look at: wheels-copy-jumps: our car whole, on the road.
ensure host
cmd god on
cmd police off
at jumps-street
take_car
mark
# no ground: --drive-road is the road's height for the mock's car, no spot of ours
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --drive-through --drive-road -918.99,62.84,0.022 --vehicle Vehicle.v_sportbike2_arch_player --drive-seconds 60 --body female
expect 'joined \(player [0-9]+' 20
expect 'seated in seat_front_left' 40
expect "wheels: our car pushed player [0-9]+'s car at [0-9.]+ m/s" 40
pause 20 # measure: time-based: some five turns of 4 s, a jump at each
cmd perf
expect 'perf: script tick [0-9.]+ ms mean' 5
# (`drive`: the partners' cars, moved; `puppets street`: the street and its proxies.)
note "frame cost: $(since | grep -oE 'script tick [0-9.]+ ms mean' | tail -1), $(since | grep -oE '(puppets street|, drive) [0-9.]+ \(max [0-9.]+\)' | tail -2 | tr -d ',' | tr '\n' ' ')"
shot wheels-copy-jumps
note "jumps: $(since | grep -oE '[0-9.]+ m from its place: teleported' | grep -oE '^[0-9]+' | tr '\n' ' ')m; hits: $(since | grep -oE "our car pushed player [0-9]+'s car at [0-9.]+" | grep -oE '[0-9.]+$' | tr '\n' ' ')m/s"
happened "$(since | grep -c 'm from its place: teleported' || true)" "jumps of the bike's copy"
note "our car's speed, by its own body: changes of $(since | grep -oE 'its speed changed by [0-9.]+' | grep -oE '[0-9.]+$' | sort -rn | head -5 | tr '\n' ' ')m/s at most in a frame"
# (Hits, not pushes of 3 m/s and more on ours: a bike has its own weight now.)
happened "$(since | grep -cE "vehicles: our car hit player [0-9]+'s bike" || true)" "hits of the bike and our car"
reject 'vehicles: our car was thrown'
# (What we tell its driver's game: 12 m/s, our car's own and a bounce.)
reject "our car pushed player [0-9]+'s car at ([3-9][0-9]|[0-9]{3,})\."
reject 'wheels: our car is a wreck'
reject 'vehicle [0-9]+ blows up'
query seated mounted
expect_value "$seated" '~' ' seat_front_left '
cmd god off
reject 'watchdog: game thread silent'
