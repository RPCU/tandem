# As host: the mock player vanishes (no goodbye) and a game under its name joins again within the grace time: away at the timeout (its body gone, its place kept), back under the same id (its body built again), never shown as leaving or joining
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance c)
ensure host
address=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
peer join "$address:27450" --mode mirror --offset 2,0,0 --body female --name comeback --vanish-at 20
expect 'comeback joined \(player [0-9]+' 20
expect 'puppet [0-9]+: controller handed to the engine' 30
mark
expect_peer 'vanishing \(--vanish-at\)' 30
expect 'player [0-9]+ away: silent past the timeout' 15
expect 'coop notice: comeback lost the connection' 5
# Its game "restarts": the same name, within the 180 s grace time.
peer2 join "$address:27450" --mode mirror --offset 2,0,0 --body female --name comeback
expect 'player [0-9]+ back from away \(comeback\)' 30
expect 'coop notice: comeback is back' 5
expect_peer2 'in the session: player [0-9]+, host 1' 10
expect 'puppet [0-9]+: controller handed to the engine' 30
reject 'player [0-9]+ left'
reject 'coop notice: comeback (joined|left) the session'
reject 'watchdog: game thread silent'
