# Duplicate names: two mock players join as Nova and nova while we host as Nova (the host role's name, tools/game.sh): we show them as Nova (2) and nova (3), each hears its own, and markers and the HUD say so
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-22 (sweep)
ensure host
address=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
cmd coop name
expect 'coop: name "Nova"' 10
peer join "$address:27450" --mode mirror --offset 2,0,0 --body female --name Nova
expect 'Nova \(2\) joined \(player [0-9]+' 20
expect_peer 'the session shows us as Nova \(2\) \(Nova is taken\)' 20
peer2 join "$address:27450" --mode mirror --offset -2,0,0 --body male --name nova
expect 'nova \(3\) joined \(player [0-9]+' 20
expect_peer2 'the session shows us as nova \(3\) \(nova is taken\)' 20
# Each guest learns the other under its shown name.
expect_peer '\+ player [0-9]+ \(nova \(3\)\)' 20
expect_peer2 '\+ player [0-9]+ \(Nova \(2\)\)' 20
expect 'marker: player [0-9]+ \(Nova \(2\)\) on the puppet' 30
expect 'marker: player [0-9]+ \(nova \(3\)\) on the puppet' 30
expect 'hud: entry for player [0-9]+ \(Nova \(2\)\)' 30
expect 'hud: entry for player [0-9]+ \(nova \(3\)\)' 30
# Two plates, two names, two colours: look at the screenshot.
shot names-duplicate
# The second one ("--trace" follows its name when golden traces are on).
pkill -f -- 'tandem-peer .*--name nova( |$)' || true
expect 'player [0-9]+ left' 45
reject 'watchdog: game thread silent'
