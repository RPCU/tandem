# Two games: the partner sets off an explosive barrel; it goes up on both screens, from the partner's puppet on ours, and stays gone on both
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# Where: DEVICES_AT (a fixture or "X Y Z": a spot 10 to 40 m from a whole
# explosive barrel; unset: found in game, find_spot barrel 10 40).
# To look at and listen to: one blast on each screen, with its sound, at the
# same moment give or take a ping; the wreck left on both; neither V hurt
# at that distance.
ensure host
at_device DEVICES_AT barrel 10 40
partner_join
cmd device near barrel
expect 'devices: nearest barrel [0-9a-f]+ [A-Za-z]+ at ' 10
barrel=$(since | grep -oE 'nearest barrel [0-9a-f]+' | tail -1 | cut -d' ' -f3)
note "the barrel: $barrel"
cmd where
expect 'where: [-0-9.]+ ' 5
read -r x y z < <(since | grep -oE 'where: [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $2, $3, $4 }')
# (Toward the barrel from our V: beside it another one may be the nearer.)
query bat device "$barrel" where
pat "$(awk -v x="$x" -v y="$y" -v b="$bat" 'BEGIN { split(b, p, " "); dx = p[1] - x; dy = p[2] - y; d = sqrt(dx * dx + dy * dy); if (d < 1) d = 1; printf "%.2f %.2f", x + dx / d * 2.5, y + dy / d * 2.5 }') $z"
pnear barrel "$barrel"
shot pair-barrel-before
mark
pmark
pcmd device explode barrel
expect_partner "devices: $barrel [A-Za-z]+ changed here \\([a-z]+, [a-z+]*exploded[a-z+]*, value -?[0-9]+\\): asked of the host" 10
shotpair pair-barrel-going-off # (F48, 2026-12-24) both screens while it goes off
expect "devices: player [0-9]+ operated $barrel" 10
# From the partner's puppet: its kills and its crime are the partner's.
expect "devices: $barrel [A-Za-z]+ set off by player [0-9]+.s puppet" 5
expect "devices: $barrel [A-Za-z]+ after player [0-9]+.s request: [a-z]+, [a-z+]*exploded" 10
pause 2 # settle: the screenshot shows the blast
shotpair pair-barrel-blast
compare devices "$barrel"
# Gone on both: neither game finds it whole any more.
mark
pmark
cmd device near barrel
expect 'devices: (nearest barrel [0-9a-f]+ |no barrel within)' 10
reject "nearest barrel $barrel "
pcmd device near barrel
expect_partner 'devices: (nearest barrel [0-9a-f]+ |no barrel within)' 10
reject_partner "nearest barrel $barrel "
reject 'watchdog: game thread silent'
