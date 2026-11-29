# Duplicate names: two mock players join as Victor and victor while we host as Victor (the host role's name, tools/game.sh): we show them as Victor (2) and victor (3), each hears its own, and markers and the HUD say so
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-22 (sweep)
ensure host
address=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
cmd coop name
expect 'coop: name "Victor"' 10
peer join "$address:27450" --mode mirror --offset 2,0,0 --body female --name Victor
expect 'Victor \(2\) joined \(player [0-9]+' 20
expect_peer 'the session shows us as Victor \(2\) \(Victor is taken\)' 20
peer2 join "$address:27450" --mode mirror --offset -2,0,0 --body male --name victor
expect 'victor \(3\) joined \(player [0-9]+' 20
expect_peer2 'the session shows us as victor \(3\) \(victor is taken\)' 20
# Each guest learns the other under its shown name.
expect_peer '\+ player [0-9]+ \(victor \(3\)\)' 20
expect_peer2 '\+ player [0-9]+ \(Victor \(2\)\)' 20
expect 'marker: player [0-9]+ \(Victor \(2\)\) on the puppet' 30
expect 'marker: player [0-9]+ \(victor \(3\)\) on the puppet' 30
expect 'hud: entry for player [0-9]+ \(Victor \(2\)\)' 30
expect 'hud: entry for player [0-9]+ \(victor \(3\)\)' 30
# Two plates, two names, two colours: look at the screenshot.
shot names-duplicate
# The second one ("--trace" follows its name when golden traces are on).
pkill -f -- 'tandem-peer .*--name victor( |$)' || true
expect 'player [0-9]+ left' 45
reject 'watchdog: game thread silent'
