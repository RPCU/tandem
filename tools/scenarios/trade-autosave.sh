# Hosting with real saves: after a trade of eddies alone our game asks for one autosave of its own, it is written, and no second one is asked for
# shellcheck shell=bash disable=SC2317,SC2154
# docs/architecture/trade.md, "What stays open". Test games never save
# (saves = off), so no other trade scenario sees this. On a test instance
# only, in its own prefix, never the player's game: it leaves one autosave
# there, 100 eddies poorer, the newest one, which the next start loads.
ensure host saves=on
mark
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male --trade-offer --trade-accept
expect 'joined \(player [0-9]+' 30
expect 'trade: .* asks us to trade' 40
query money money
cmd trade accept
expect 'trade: table open with' 10
cmd trade money 100
cmd trade agree
expect 'trade: applied with .*: gave 0 stacks and 100 eddies, took 0 stacks and 0 eddies' 30
query paid money
expect_changed "$money" "$paid" -100
# 10 s after the trade at the earliest, then once the game's locks allow it.
expect 'trade: the game.s own autosave asked for' 90
expect 'trade: a save of the game holds the trade' 60
pause 15 # settle: one asked for again would be within seconds
at_most 1 'trade: the game.s own autosave asked for'
happened "$(since | grep -c 'trade: a save of the game holds the trade' || true)" 'save that holds the trade'
reject 'trade: no autosave asked for'
reject 'watchdog: game thread silent'
# Saving is on for this run alone.
$game stop >/dev/null
