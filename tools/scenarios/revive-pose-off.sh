# With the player's own switch `pose = off` a downed partner keeps clothes, head and arms, down and up again: 0.4.0 laid it in a workspot of the dead
# shellcheck shell=bash disable=SC2317
ensure host pose=off
expect_degraded 'pose stream'
at test-field
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --ahead 3 --body female --go-down 18
expect 'joined \(player [0-9]+' 20
cmd revive fresh
expect 'revive fresh: no recent revive' 5
expect 'puppet [0-9]+: controller handed to the engine' 30
pause 3 # settle: its look and clothes on
body_whole
shot revive-pose-off-before
expect_peer 'our V is down \(--go-down\)' 20
expect 'revive: tandem-peer is down' 5
happened 1 'fall of a partner with the pose stream off'
pause 4 # settle: 0.4.0 had it in the workspot at once
# To look at: the partner whole (it stands, a known limit).
aim_at_partner ours tandem-peer
shot revive-pose-off-down
body_kept 'down'
cmd revive hold
expect 'revive: we revived tandem-peer' 20
expect 'revive: tandem-peer is up' 5
pause 3 # settle: it is up
shot revive-pose-off-after
body_kept 'up again'
reject 'puppet [0-9]+ in workspot'
reject 'watchdog: game thread silent'
