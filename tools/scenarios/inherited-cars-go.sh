# As host: a guest's cars shown here are ours when it vanishes; each one of ours on a body we spawned goes once settled and out of sight, and no spawned body stays that nothing tracks (the host's street thinned as they piled up: pair-partner-riders, 2026-12-23)
# shellcheck shell=bash disable=SC2317
# docs/architecture/traffic.md, "Left over". The mock player owns its area
# and runs three cars there, walks up (its cars shown here as proxies on
# bodies we spawn), then vanishes: the host inherits them on the same
# bodies. Our V goes 300 m off (beyond 120 m the view does not matter, as
# leftover-cars): every such body is removed, and `street list` counts none
# off our lists that nothing tracks. Unattended: every check is read from
# the log.
ensure host
address=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
peer join "$address":27450 --name far --mode region --region-far 400 --region-walk-at 10 --region-speed 20 \
  --region-cars 3 --vanish-at 45
expect 'in the session as player|joined \(player' 30
expect 'regions: linked with player [2-9]' 40
expect 'street: vehicle [0-9]+ .* of player [2-9] \(flags [0-9]+\) spawning at' 30
expect_peer 'vanishing \(--vanish-at\)' 60
expect 'player [0-9]+ away: silent past the timeout' 15
expect 'street: handover in: vehicle [0-9]+ from player [0-9]+ \(inherited\)' 10
# (They stand by our V, 8 m from it: ours to share while it is there.)
# Our V goes 300 m off: out of everyone's reach, the guest's place kept for
# 180 s but no body of it here (a puppet made for it by the consistency check
# held every car around it on our street, 2026-12-24).
cmd where
expect 'where: [-0-9.]+ ' 5
read -r x y z < <(since | grep -oE 'where: [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $2, $3, $4 }')
far=$(awk -v x="$x" 'BEGIN { print x + 300 }')
cmd teleport "$far $y $z"
expect 'leftovers: .* a car of ours on a body we spawned goes once settled and out of sight' 30
expect 'leftovers: .* removed out of sight, [0-9.]+ m from our V' 40
await_report 30 'street list: spawned bodies: .* 0 nobody tracks' street list
reject 'consistency: player [0-9]+ in the session had no puppet, spawning one'
reject 'watchdog: game thread silent'
# Back as the harness had it.
cmd teleport "$x $y $z"
