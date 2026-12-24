# Two games: the partner's game is killed while its V scans; our world, slowed by its bubble, runs again within seconds by itself, before the connection is given up
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# time.md, "The scanner's slow time is a bubble too": a bubble holds while its
# V is heard (BubbleWatch, 1 s). The worst this can do is a V left at 3 %.
# (The partner's game is started again by the next scenario that needs it.)
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
mark
pcmd time scan 0.03 60
expect 'time: our V slowed to 0\.0[0-9]*, our world with it .in another V.s bubble, a scanner.s.' 5
mark
from=$SECONDS
pgame stop >/dev/null 2>&1 || true
# Its game is gone: nothing of it to check at the end.
# shellcheck disable=SC2034 # (tools/scenario.sh partner_checks reads it)
partnered=''
expect "time: player $pid's bubble ended here: nothing heard of its V for a second" 10
expect 'time: our V back to its own speed after [0-9]' 2
note "our world ran again $((SECONDS - from)) s after its game was told to stop"
# Our world's clock keeps up with the real one.
query clock1 world sim
pause 2 # measure: the world's clock over two seconds of real time
query clock2 world sim
awk -v a="$clock1" -v b="$clock2" 'BEGIN { exit !(b - a > 1.5) }' || fail "our world still runs slow: $clock1 -> $clock2 in 2 s"
query slow dilation
expect_value "$slow" = no
reject 'time: our V slowed to'
happened "$(since | grep -c "time: player $pid's bubble ended here: nothing heard" || true)" 'bubble of a killed game ended'
reject 'watchdog: game thread silent'
