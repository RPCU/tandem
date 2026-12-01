# Two games: a pane the partner breaks breaks on our screen too, and the session's record of what broke is the same on both
# shellcheck shell=bash disable=SC2317
# needs two games
# regression: passed in game 2026-11-28 (#148)
# Where: GLASS_AT (a fixture or "X Y Z [YAW]": V looking at a window or a
# glass pane, a shop front, a bus shelter; default kabuki-market).
# To look at: the pane the partner's V looks at shatters on both screens (the
# pieces fall each game's own way), nobody is hurt.
ensure host
at "${GLASS_AT:-kabuki-market}"
partner_join
# The partner 2 m behind our V, looking where it looks. (Put on our V's own
# spot, the two bodies pushed each other 104 m down the street in 26 s,
# breaking what they ran into, 2026-12-01.)
read -r gx gy gz gyaw <<<"$(spot "${GLASS_AT:-kabuki-market}")"
gy=$(awk -v y="$gy" 'BEGIN { print y - 2.0 }')
pat "$gx $gy $gz ${gyaw:-0}"
mark
pmark
cmd glass
expect 'objects: [0-9]+ break\(s\) told, [0-9]+ replayed' 5
# The partner breaks what it looks at (an impulse there, as a blast would):
# its game sees the break and tells it. A pane an earlier run broke stays
# broken while the street is loaded (2026-11-28): it turns until something
# it looks at breaks, eight headings at most.
broke=''
for yaw in 0 45 90 135 180 225 270 315; do
  pat "$gx $gy $gz $yaw"
  pmark
  pcmd glass break
  expect_partner 'glass: an impulse of [0-9.]+ m at \(' 5
  # (Its break told, 6 s at most.)
  for _ in $(seq 1 60); do
    if psince | grep -qE 'glass: (part [A-Za-z0-9_]+ of [0-9a-f]+|a piece of the world) broke here at \(.*\): told'; then break; fi
    sleep 0.1
  done
  if psince | grep -qE 'glass: (part [A-Za-z0-9_]+ of [0-9a-f]+|a piece of the world) broke here at \(.*\): told'; then
    broke=$yaw
    break
  fi
done
[ -n "$broke" ] || fail "nothing the partner looked at broke (eight headings)"
note "the partner broke something looking at $broke degrees"
expect 'glass: player [0-9]+ broke (part|something)' 10
pause 2 # settle: the screenshot shows the pane broken
shot pair-glass
cmd glass
expect 'objects: [0-9]+ break\(s\) told, [1-9][0-9]* replayed' 5
compare glass
reject 'watchdog: game thread silent'
