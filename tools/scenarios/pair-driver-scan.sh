# Two games: our V (the host) drives with the partner's V beside it and holds the scanner on the way: no slow motion with a partner aboard, on our game nor on the partner's, whose picture of the car keeps its speed; the partner out, the driver's scanner is the game's own again
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# vehicle-combat.md, "Quickhacks from the passenger's seat" (the driver's part).
# An enemy stands in sight: the scanner slows time only for one it can see.
allow_fallback "hit shown by twitch"
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
cmd god on
pcmd god on
cmd police off
expect 'police: off for the test' 5
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
mark
pcmd vehicle ride
await_value seated '~' ' seat_(front_right|back_left|back_right) ' 15 mounted player "$pid"
expect 'seat hacks: our V drives with a partner aboard: true' 10
pause 2 # settle: the seat's entry animation ends (no line says it)
await_pvalue pworld = running 15 world
cmd npc hostile puppets in sight
expect 'npc hostile: .* spawning \(true\)' 10
pause 2 # settle: the ganger stands
# metres A B: between two places "x y z".
metres() { awk -v a="$1" -v b="$2" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.1f", sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2) }'; }
mark
pmark
$game pilot run tools/pilot/routines/car-throttle-scan.pilot >"$out/pilot-scan.log" 2>&1 &
driver=$!
expect 'test query: scan = scanner on, ' 20
# The scanner is on: the partner's V, seated in its copy of the car, one
# second apart by its own clock. Slowed (the scanner's 0.05) it would crawl.
pquery before position
pause 1 # measure: the way the partner's V makes in a second
pquery after position
way=$(metres "$before" "$after")
note "the partner's V made $way m in about a second of its driver's scan"
awk -v w="$way" 'BEGIN { exit !(w > 3) }' || fail "the car crawled on the partner's game while its driver scanned: $way m"
wait "$driver" || fail "our pilot: $(grep -E 'FAIL|WARN' "$out/pilot-scan.log" | tail -2 | tr '\n' ' ')"
expect 'test query: scan = scanner on, .*, slowed false, rides false' 5
reject 'test query: scan = .*, slowed true'
reject_partner 'time: bubble of player [0-9]+: [1-9]'
# ---- the partner out: the driver's scanner is its own again ----
mark
pcmd vehicle unride
expect 'seat hacks: our V drives with a partner aboard: false' 30
# The same drive alone, an enemy in sight: what the game gives a driver (not
# failed on: whether it slows time at the wheel at all was never seen).
cmd npc hostile puppets in sight
expect 'npc hostile: .* spawning \(true\)' 10
pause 2 # settle: the ganger stands
mark
$game pilot run tools/pilot/routines/car-throttle-scan.pilot >"$out/pilot-alone.log" 2>&1 || true
note "a driver alone: $(since | grep -oE 'test query: scan = .*' | tail -1)"
cmd npc hostile clear
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
