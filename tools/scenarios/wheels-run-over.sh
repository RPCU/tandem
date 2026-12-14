# As the host, the guest's car copy driven through our V on foot, pass after pass: it runs our V over as the game's own car would (knock and damage, whatever the friendly fire rule), once per pass, and our V lives
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-29 (sweep)
# vehicle-combat.md ("What a copy causes is not ours": but what hits our
# own V is our game's; a car copy running over our V on foot is vanilla's
# PlayerPuppet.OnCarHitPlayer here, Attacks.CarHitPlayer, and the driver's
# game sends nothing of it). The mock player drives back and forth through
# our V, 25 m each way at 12 m/s (--drive-through).
# To look at: the copy driving into V, V knocked aside, its health bar.
ensure host
# Starts the watch of our V's lowest health (query lowest, below).
query before health
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --drive-through --body female
expect 'joined \(player [0-9]+' 20
expect_peer 'driving Vehicle\.[A-Za-z0-9_]+ \(0x[0-9a-f]+\) in seat_front_left' 20
expect 'copy spawning' 30
expect 'seated in seat_front_left' 30
# Five passes or so (one every 4 s).
pause 20 # settle: five passes or so through our V; the checks below read them
shot wheels-run-over
# The copy reached our V: run over as by any car of our game (the record
# by its name in our table, or by its id from a DLL older than the name).
expect "hit taken: our V's, by [^(]*\(attack (Attacks\.CarHitPlayer|<TDBID:131F31A3:14>)," 5
# Once per pass: no two hits on our V within 1 s (vanilla's own knock-down
# allows one per 5 s; a second would be the driver's game sending its side).
# The car's hits only: another hit 1 s before one (type 8, 31 %, by nobody
# the others know, 2026-12-14) is not the copy's twice.
synced
twice=$(since | grep -E "hit taken: our V's, by [^(]*\(attack (Attacks\.CarHitPlayer|<TDBID:131F31A3:14>)," | awk '{ split(substr($2, 1, length($2) - 1), t, ":"); at = t[1] * 3600 + t[2] * 60 + t[3]; if (n++ && at - prev < 1.0) near++; prev = at } END { print near + 0 }')
expect_value "$twice" = 0
# Our V lives through the passes (its lowest before "after" restarts it).
query lowest health low
expect_value "$lowest" '>=' 1
query after health
expect_value "$after" '>=' 1
# The copy's hits are not ours to apply on anything else, nor a strike.
reject 'outcomes: [0-9]+ struck by player'
cmd vehicle clear
expect 'vehicle clear: done' 10
reject 'watchdog: game thread silent'
