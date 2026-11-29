# As the host, the guest's car copy driven through our V on foot, pass after pass: with friendly fire off (the default) it hurts nobody, our V's health never drops
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-29 (sweep)
# vehicle-combat.md ("What a copy causes is not ours": the one exception is
# our own V, hurt here only while friendly fire is on; off, the copy's
# collision deals our V nothing, its knock stays). The mock player drives
# back and forth through our V, 25 m each way at 12 m/s (--drive-through).
# To look at: the copy driving into V (V knocked aside or not: the game's
# own, not asserted), V's health bar whole.
ensure host
# Our V's health from here, and its lowest since.
query before health
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --drive-through --body female
expect 'joined \(player [0-9]+' 20
expect_peer 'driving Vehicle\.[A-Za-z0-9_]+ \(0x[0-9a-f]+\) in seat_front_left' 20
expect 'copy spawning' 30
expect 'seated in seat_front_left' 30
# Five passes or so (one every 4 s).
pause 20 # settle: five passes or so through our V; its health must not fall in them (the checks below)
shot wheels-run-over
query after health
expect_changed "$before" "$after" same
query lowest health low
expect_value "$lowest" '>=' "$before"
# The copy's hits are not ours to apply on anything else either.
reject 'outcomes: [0-9]+ struck by player'
cmd vehicle clear
expect 'vehicle clear: done' 10
reject 'watchdog: game thread silent'
