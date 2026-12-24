# As host: down with a partner up, a note says how long before our V gets up by itself
# shellcheck shell=bash disable=SC2317
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
cmd revive fresh
expect 'revive fresh: no recent revive' 5
cmd revive down
expect 'revive: our V is down \(revivable\)' 10
expect 'revive: nobody reviving us: 1[12][0-9] s before we get up beside tandem-peer, said on screen' 5
# To look at: "UP BESIDE TANDEM-PEER IN N S IF NOBODY REVIVES YOU" near the
# top, whole, clear of the notice line; a minute later, a minute less.
pause 5 # settle: the "You are down" notice gone before the screenshot
shot revive-countdown
pause 55 # half of its 120 s gone
shot revive-countdown-half
reject 'revive: our V is out'
cmd revive fresh
reject 'watchdog: game thread silent'
