# As host: the mock player starts reviving our downed V and vanishes (no goodbye): the revive bar goes, and with nobody left our V dies the game's way (leaving or losing the session is no way out of being down)
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-22 (sweep)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --revive 3 --vanish-at 25
expect 'joined \(player [0-9]+' 20
expect 'revive: another player is here: our V goes down instead of dying' 20
# The mock must vanish (--vanish-at 25, from the join) while it revives us,
# which starts 3 s after our fall and ends 10 s later: a fall 12 to 22 s
# after the join. 17, the middle (12 fell at 11.7 s, and the revive ended
# 0.2 s before the vanish, regr 2026-12-01).
pause 17 # settle: paces our fall against the mock's --vanish-at
# An earlier scenario's revive must not make this fall an "out" (300 s cooldown).
cmd revive fresh
expect 'revive fresh: no recent revive' 5
cmd revive down
expect 'revive: our V is down \(revivable\)' 10
expect 'revive: tandem-peer is reviving us' 15
expect_peer 'vanishing \(--vanish-at\)' 20
# 5 s of silence, then the host's own rules: the reviver is gone, nobody is up.
expect 'player [0-9]+ away: silent past the timeout' 15
expect 'coop notice: tandem-peer lost the connection' 5
expect 'revive: (our reviver \(player [0-9]+\) is gone|tandem-peer stopped reviving us)' 5
expect 'revive: our V dies: death screen' 15
reject 'revive: our V is up at 40 %'
reject 'watchdog: game thread silent'
# The death screen stays until a save loads: the game is stopped, and the
# next scenario's ensure starts it again.
$game stop >/dev/null
