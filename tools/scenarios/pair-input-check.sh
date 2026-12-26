# Two games: both take input before a block of two-game runs: each V walks (the pilot's move calibration), the partner takes its car and drives it a few metres, then gets off
# shellcheck shell=bash disable=SC2154
# needs two games
# Not a feature's test: run it before a block of two-game drives, and stop the
# block when it fails (a game that takes no input reads as each one's fault).
ensure host
partner_join
cmd god on
pcmd god on
mkdir -p "$out"
# Both on level ground first: where the last scenario left V read as dead
# input (a wall, a median).
read -r x y z yaw <<<"$(spot "${CHECK_AT:-test-field}")"
at "$x $y $z $yaw"
pat "$(awk -v x="$x" -v y="$y" -v w="$yaw" 'BEGIN { r = w * 3.14159265 / 180; printf "%.2f %.2f", x - 6 * cos(r), y - 6 * sin(r) }') $z $yaw"
pause 2 # settle: the teleports land
query ourspot position
pquery theirspot position
for v in "$ourspot" "$theirspot"; do
  awk -v c="$v" -v z="$z" -v w="$yaw" 'BEGIN { split(c, p, " "); h = p[3] - z; if (h < 0) h = -h; d = p[4] - w; while (d > 180) d -= 360; while (d < -180) d += 360; if (d < 0) d = -d; exit !(h <= 1.5 && d <= 20) }' || fail "not staged: a V stands at $v, not on the road at $x $y $z heading $yaw"
done
S=$out
printf '%s\n' 'limit 40' 'needs veh == 0' 'calibrate move' >"$S/foot.pilot"
printf '%s\n' 'limit 40' 'needs veh == 1' 'stick left 0 1 3' 'stick left 0 -1 2' 'optional until speed < 1 timeout 8' >"$S/car.pilot"
$game pilot run "$S/foot.pilot" >"$out/pilot-foot.log" 2>&1 || fail "our V did not walk: $(tail -2 "$out/pilot-foot.log" | tr '\n' ' ')"
pgame pilot run "$S/foot.pilot" >"$out/pilot-partner-foot.log" 2>&1 || fail "the partner's V did not walk: $(tail -2 "$out/pilot-partner-foot.log" | tr '\n' ' ')"
take_car partner
pquery before position
pgame pilot run "$S/car.pilot" >"$out/pilot-partner-car.log" 2>&1 || fail "the partner's car did not move: $(grep -E 'FAIL' "$out/pilot-partner-car.log" | tail -1)"
pquery after position
moved=$(awk -v a="$before" -v b="$after" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.1f", sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2) }')
note "the partner's car moved $moved m"
pgame pilot run tools/pilot/routines/leave-car.pilot >"$out/pilot-partner-off.log" 2>&1 || note "the partner did not get off"
happened 1 "input taken on both games (walk, drive $moved m)"
