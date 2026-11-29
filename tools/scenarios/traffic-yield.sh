# As host: a guest's V standing on foot in a lane of our traffic: our cars stop for it as they do for our own V, and drive on once it is clear (a guest's car ran a host's V over and carried it 750 m, 2026-11-22)
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-29 (sweep)
# Needs a street with traffic: our V at YIELD_AT (a fixture or "X Y Z
# [YAW]", default drake-ave), the mock 6 m to the west of it (world X). The
# lane is found in game: where a car of ours heading north drives now (the
# next one in its lane comes through that spot), the mock put there, our V
# 6 m east of it, on the kerb side. The fixture alone left the mock 10 m off
# the road, east of its lanes (cars at X -1619 to -1632 by Y 1772, the mock
# at -1602; five runs, 2026-11-22, no stop in 120 s).
ensure host
at "${YIELD_AT:-drake-ave}"
pause 5 # settle: the street's traffic comes round our V before the guest joins (no line says so)
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode mirror --offset -6,0,0 --body female
expect 'joined \(player [0-9]+' 20
expect 'puppet [0-9]+: controller handed to the engine' 30
await_report 13 'street count: [0-9]+ \([1-9][0-9]* run by us' street count
# A car heading north (yaw within 60 degrees of 0: its right, the kerb, is
# east), 15 to 80 m from our V, the nearest: its place is in its lane.
lane=''
for _ in 1 2 3 4 5 6; do
  mark
  cmd street lanes
  expect 'street lanes: [0-9]+ driven car\(s\) of ours listed' 5
  lane=$(since | sed -n 's/.*street lanes: vehicle [0-9]* at \(-\{0,1\}[0-9.]*\) \(-\{0,1\}[0-9.]*\) \(-\{0,1\}[0-9.]*\) yaw \(-\{0,1\}[0-9.]*\), \([0-9.]*\) m from our V.*/\5 \1 \2 \3 \4/p' |
    awk '$1 >= 15 && $1 <= 80 && ($5 < 60 && $5 > -60 || $5 > 300) { print }' | sort -n | head -1)
  [ -z "$lane" ] || break
  pause 5 # settle: the next try, when other cars have come
done
[ -n "$lane" ] || fail "no car of ours heading north 15 to 80 m from our V to stand in the lane of"
read -r _ lx ly lz _ <<<"$lane"
note "lane spot $lx $ly $lz (${lane%% *} m from our V)"
at "$(awk -v x="$lx" -v y="$ly" -v z="$lz" 'BEGIN { printf "%.2f %.2f %.2f 90", x + 6, y, z }')"
# A car of ours comes up to the puppet and stops (the crowd's own stop
# pattern, its horn), then drives on when the lane is clear or goes round.
expect 'street: vehicle [0-9]+ stops for a player on foot in its lane' 120
shot traffic-yield
cmd street lanes
expect 'street lanes: [0-9]+ driven car\(s\) of ours listed, [1-9][0-9]* stop\(s\) for a player on foot' 5
reject 'watchdog: game thread silent'
# By hand: the car stops short of the puppet and honks; the puppet is never
# pushed; the cars behind queue up as behind our own V.
