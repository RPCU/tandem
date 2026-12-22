# As host: a guest that runs its own street links with us at once, 35 m in front of our V: its cars come in our sight drawn in by the game's dissolve, never held back
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# The mock's area round a point in front of our V (--region-at; it stays:
# --region-walk-at -1), so the link forms as it joins and its cars' proxies
# appear within 50 m in our sight (traffic.md, "Coming into sight").
# To look at: the cars fading in (the shot is taken as they come).
ensure host
cmd where
expect 'where: [-0-9.]+ ' 5
read -r x y z < <(since | grep -oE 'where: [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $2, $3, $4 }')
# Facing +Y (yaw 0), the mock's street ahead.
at "$x $y $z 0"
address=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
mark
# The mock's cars stand about 40 m east of its point (2026-12-20: at 50 m
# from our V, 50 degrees off its view, none counted in sight): its point
# 35 m west of that, 25 m ahead, puts them ahead of our V.
peer join "$address":27450 --name near --mode region --region-at "$(awk -v x="$x" 'BEGIN { print x - 35 }'),$(awk -v y="$y" 'BEGIN { print y + 25 }'),$z" \
  --region-far 35 --region-walk-at -1 --region-npcs 0 --region-cars 3
expect 'in the session as player|joined \(player' 30
expect 'regions: linked with player [2-9]' 30
expect 'street: vehicle [0-9]+ .* of player [2-9] \(flags [0-9]+\) spawning at' 30
shot traffic-link-dissolve
pause 5 # settle: every proxy's body ready
cmd street list
expect 'street list: .* in sight within 50 m since the start: [1-9][0-9]* came \([1-9][0-9]* dissolved in\)' 10
reject 'engine: .*dissolve OFF'
reject 'watchdog: game thread silent'
