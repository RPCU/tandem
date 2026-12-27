# As the host, in our own slow motion (0.25), the guest's car driven through our V on foot, its world not slowed: the engine reads it at its own 12 m/s, not at 48, our V is hit and lives
# shellcheck shell=bash disable=SC2317,SC2154
# vehicle-combat.md ("In our slow motion a partner's car pushes our V by its
# own speed"): the copy is moved over its own world's step (moves::MoveSeconds,
# worldRate). The mock player's world never slows (a partner in a slow motion
# of its own, a host with time_host = bubble), and it drives back and forth
# through our V at 12 m/s, as in wheels-run-over.
# To look at: V knocked aside as by a car at 12 m/s, not flung.
ensure host
query before health
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --drive-through --body female
expect 'joined \(player [0-9]+' 20
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
expect_peer 'driving Vehicle\.[A-Za-z0-9_]+ \(0x[0-9a-f]+\) in seat_front_left' 20
expect 'copy spawning' 30
expect 'seated in seat_front_left' 30
# fastest: the highest speed the engine reads of the copy in 8 looks, and how
# far our V went in them (the push itself, for a look by eye: a pass each 4 s).
fastest() {
  local most=0 now='' began='' ended=''
  query began position
  for _ in 1 2 3 4 5 6 7 8; do
    query now car speed "$pid"
    most=$(awk -v a="$most" -v b="${now:-0}" 'BEGIN { print (b + 0 > a + 0) ? b + 0 : a + 0 }')
    pause 0.4 # measure: looks spread over a pass and its turn
  done
  query ended position
  note "our V went $(awk -v a="$began" -v b="$ended" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.1f", sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }') m in these looks"
  echo "$most" >"$out/fastest"
}
fastest
normal=$(cat "$out/fastest")
note "the copy reads $normal m/s at most in normal time"
expect_value "$normal" '>=' 8
expect_value "$normal" '<=' 14
mark
cmd time test 0.25 20
expect 'time: our abilities 1 \(world speed 0.25' 5
fastest
slow=$(cat "$out/fastest")
note "and $slow m/s at most in our slow motion of 0.25 (48 before worldRate)"
# (Its own 12 m/s and 2 for a correction: the speed the hit goes by. The first
# run read 20.32: the mock's car went through where V was at the moment, a V it
# pushed along took it along, so that was its true speed, 2026-12-27.)
expect_value "$slow" '<=' 14
expect_value "$slow" '>=' 8
pause 12 # settle: the slow motion's rest, passes of the copy through our V; the checks below read them
shot wheels-run-over-slowmo
expect "hit taken: our V's, by [^(]*\(attack (Attacks\.CarHitPlayer|<TDBID:131F31A3:14>)," 5
query lowest health low
expect_value "$lowest" '>=' 1
happened 1 'pass of a car through our V in our slow motion'
reject 'outcomes: [0-9]+ struck by player'
cmd vehicle clear
expect 'vehicle clear: done' 10
reject 'watchdog: game thread silent'
