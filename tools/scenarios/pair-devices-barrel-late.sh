# Two games: a barrel our game blew up while the partner was out of the session, standing whole in front of the partner, is its wreck on the partner's screen the moment it joins, with no blast
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-11-28 (#153)
# Where: DEVICES_AT (a fixture or "X Y Z": a spot 10 to 40 m from a whole
# explosive barrel; unset: found in game, find_spot barrel 10 40).
# To look at: on the partner's screen the barrel stands whole until the
# join, then is its wreck at once, silently (the blast was ours, before it
# came); on ours, the wreck since our blast.
ensure host
at_device DEVICES_AT barrel 10 40
partner_join
mark
cmd device near barrel
line=$(await 'devices: nearest barrel [0-9a-f]+ [A-Za-z]+ at ' 10) || fail "no whole barrel within 200 m"
[[ $line =~ nearest\ barrel\ ([0-9a-f]+)\ ([A-Za-z]+)\ at ]] || fail "unreadable: $line"
barrel=${BASH_REMATCH[1]} cls=${BASH_REMATCH[2]}
note "the barrel: $barrel $cls"
cmd where
expect 'where: [-0-9.]+ ' 5
read -r x y z < <(since | grep -oE 'where: [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $2, $3, $4 }')
# (Toward the barrel from our V: beside it another one may be the nearer.)
query bat device "$barrel" where
pat "$(awk -v x="$x" -v y="$y" -v b="$bat" 'BEGIN { split(b, p, " "); dx = p[1] - x; dy = p[2] - y; d = sqrt(dx * dx + dy * dy); if (d < 1) d = 1; printf "%.2f %.2f", x + dx / d * 2.5, y + dy / d * 2.5 }') $z"
pnear barrel "$barrel"
pquery plook device "$barrel" look
expect_value "$plook" = whole
# The partner leaves; our V blows the barrel up; the partner, still beside
# it, its own copy whole, joins again.
pcmd coop leave
expect_partner 'devices: session over, ' 15
expect 'player [0-9]+ left' 13
mark
cmd device explode barrel
# Its fuse, then its mesh swapped for the wreck (the game's own delays).
await_value look = wreck 12 device "$barrel" look
pquery plook device "$barrel" look
expect_value "$plook" = whole
pquery before health
shot pair-barrel-late-before
pmark
pcmd coop join "127.0.0.1:$game_port"
expect_partner 'in the session as player [0-9]+' 30
expect_partner "devices: $barrel $cls set as the host's wreck, in front of us" 15
pause 3 # settle: a blast here would hurt the partner's V in this window (its health below)
pquery plook device "$barrel" look
expect_value "$plook" = wreck
pquery after health
expect_changed "$before" "$after" same
reject_partner "devices: $barrel $cls set off by"
reject_partner "devices: $barrel $cls stays whole here"
shot pair-barrel-late-after
compare devices "$barrel"
reject 'watchdog: game thread silent'
