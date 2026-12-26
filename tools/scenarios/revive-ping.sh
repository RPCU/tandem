# Down with a partner up: a tap of the phone's real key marks what our V looks at, the partner hears the mark, the phone stays closed; the hold still gets V up
# shellcheck shell=bash disable=SC2317,SC2154
# revive.md, "Down and out". To look at: revive-ping: the hint and the mark
# from the ground; revive-ping-turned: the view after the mouse moved, the
# second mark elsewhere (does the death camera turn?).
ensure host
at test-field
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
cmd revive fresh
expect 'revive fresh: no recent revive' 5
staged
mark
cmd revive down
expect 'revive: our V is down \(revivable\)' 10
expect "revive: a tap of the phone's key marks what our downed V looks at: offered" 5
pause 4 # settle: the fall over, the death state on
mark
$game hold 0.1 20 >/dev/null
expect 'comms: ping .*: marked' 5
expect_peer 'player 1 pinged: mark ' 5
shot revive-ping
query open phone open
expect_value "$open" = no
happened 1 'marks made by a downed V'
# A hold is no tap.
expect "revive: a hold of the phone's key gets our V up sooner: offered" 25
pause 2 # settle: the hint drawn
mark
$game hold 2.6 20 >/dev/null
expect 'revive: the key held: up beside tandem-peer now, [0-9]+ s sooner' 5
reject 'comms: ping '
expect 'revive: our V is up at 40 %' 45
expect 'revive: the tap marks nothing any more' 5
reject 'watchdog: game thread silent'
