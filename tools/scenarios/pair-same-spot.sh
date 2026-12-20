# Two games: both Vs put on one spot stay there, neither shoved across the street by the other's body
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-06 (~/.cache/tandem/passes.txt, four passes on 2.50)
# players.md, "Two Vs on one spot": each game's copy of the other V lets
# its collider go while our V touches it. Before, two Vs on one spot pushed
# each other 104 m down the street in 26 s (pair-glass, 2026-12-01).
# Where: SAME_AT (a fixture or "X Y Z [YAW]"; default kabuki-market, that
# street).
# To look at: on both screens the two Vs stand in each other, still.
ensure host
at "${SAME_AT:-kabuki-market}"
partner_join
read -r sx sy sz syaw <<<"$(spot "${SAME_AT:-kabuki-market}")"
mark
pmark
# The partner first, then ours on the very same spot (a fast travel to one
# point, a respawn side by side).
pat "$sx $sy $sz ${syaw:-0}"
at "$sx $sy $sz ${syaw:-0}"
expect 'player [0-9]+: its collider off \(our V [0-9.]+ m away;' 10
expect_partner 'player [0-9]+: its collider off \(our V [0-9.]+ m away;' 10
query before position
pquery pbefore position
pause 10 # settle: ten seconds on one spot; a shove is a drift, which no line says
query after position
pquery pafter position
shotpair pair-same-spot
# Neither V moved more than a metre on the flat.
moved=$(awk -v a="$before" -v b="$after" 'BEGIN { split(a, p, " "); split(b, q, " "); print sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }')
pmoved=$(awk -v a="$pbefore" -v b="$pafter" 'BEGIN { split(a, p, " "); split(b, q, " "); print sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }')
note "our V moved $moved m, the partner's $pmoved m"
expect_value "$moved" '<' 1
expect_value "$pmoved" '<' 1
# Apart again: its collider back on, on both.
pat "$(awk -v x="$sx" 'BEGIN { print x + 6.0 }') $sy $sz ${syaw:-0}"
expect 'player [0-9]+: its collider on again \(our V [0-9.]+ m away;' 10
expect_partner 'player [0-9]+: its collider on again \(our V [0-9.]+ m away;' 10
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
