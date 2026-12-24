# A partner walks, jogs and sprints and stops dead after each: its V stands where it stopped, never drawn past it and back
# shellcheck shell=bash disable=SC2317,SC2154
# To look at: 3 m ahead of our V and up to 26, there and back.
ensure host
since_s=$(remote 'date +%s')
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode course --stops --body male
expect 'joined \(player [0-9]+' 20
stopping=$(since | sed -n 's/.*joined (player \([0-9]*\).*/\1/p' | tail -1)
expect 'controller handed to the engine' 20
# Laps of six stops, 31 s each.
expect_peer 'stops: dead still from 1.6 m/s' 20
expect_peer 'stops: dead still from 7 m/s' 20
pause 50 # the laps: what is judged below
# How its body was drawn, frame by frame: this game's run record.
$game fetch-runs "$out/runs" "$since_s" || fail "no run record from the game"
frames=$(find "$out/runs" -name '*.tframes' 2>/dev/null | sort | tail -1)
[ -n "$frames" ] || fail "no run record of this session (tandem.ini run_record)"
# At a sprint, one told 0.2 s late was drawn 1.3 m past (#1224, by replay).
tools/run-stops.py "$frames" "$stopping" --most 0.15 --least 6 | tee "$out/stops.txt" | sed 's/^/  /'
[ "${PIPESTATUS[0]}" = 0 ] || fail "player $stopping was drawn past where it stopped: $(tail -1 "$out/stops.txt")"
reject 'watchdog: game thread silent'
