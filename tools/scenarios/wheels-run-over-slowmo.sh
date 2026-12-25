# As the host, in our own slow motion (0.25), the guest's car copy driven through our V on foot: its push scaled back to its real speed (12 m/s, not 48), our V hit once per pass and alive
# shellcheck shell=bash disable=SC2317,SC2154
# vehicle-combat.md ("What a copy causes is not ours"): the copy is moved
# by the world's step, so the engine reads it 1/dilation too fast and
# pushes our V by that (vehiclecombat::CopyHitScale). The mock player
# drives back and forth through our V at 12 m/s (--drive-through), as in
# wheels-run-over.
# To look at: V knocked aside as by a car at 12 m/s, not flung.
ensure host
query before health
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --drive-through --body female
expect 'joined \(player [0-9]+' 20
expect_peer 'driving Vehicle\.[A-Za-z0-9_]+ \(0x[0-9a-f]+\) in seat_front_left' 20
expect 'copy spawning' 30
expect 'seated in seat_front_left' 30
mark
cmd time test 0.25 20
expect 'time: our abilities 1 \(world speed 0.25' 5
pause 20 # settle: the slow motion's length, passes of the copy through our V; the checks below read them
shot wheels-run-over-slowmo
expect 'wheels: a partner.s car copy hit our V in slow motion \([0-9.]+ m/s read, dilation 0\.2[0-9]\): pushed as by (1[0-9]|[4-9])\.[0-9] m/s' 5
expect "hit taken: our V's, by [^(]*\(attack (Attacks\.CarHitPlayer|<TDBID:131F31A3:14>)," 5
expect 'time: test dilation over' 10
query lowest health low
expect_value "$lowest" '>=' 1
reject 'outcomes: [0-9]+ struck by player'
cmd vehicle clear
expect 'vehicle clear: done' 10
reject 'watchdog: game thread silent'
