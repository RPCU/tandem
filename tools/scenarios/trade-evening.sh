# Hosting with real saves: a guest's game ends before it answers a trade, our game saves and is started again, and the trade is said again to that guest, once
# shellcheck shell=bash disable=SC2317,SC2154
# docs/architecture/trade.md, "Another evening". Saves as trade-autosave
# does, on a test instance only: one autosave stays there, 100 eddies poorer.
case "$instance:$dir" in
main:*) fail "this scenario saves: on an instance only (two-instances.md)" ;;
*/tandem-instances/*) ;;
*) fail "not an instance's game: $dir" ;;
esac
ensure host saves=on
mark
here="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')"
peer join "$here":27450 --mode front --body male --trade-offer --trade-accept --trade-silent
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
expect 'trade: a guest has yet to answer a trade: kept with our save' 10
expect 'trade: a save of the game holds the trade' 90
reject 'trade: every trade answered'
$game stop >/dev/null
# The next evening: that autosave, the newest, is what the game starts on.
mark
ensure host saves=on
expect 'trade: our save holds trades a guest has yet to answer: 1 at the table' 180
query later money
expect_changed "$paid" "$later" same
mark
peer join "$here":27450 --mode front --body male --trade-settles
expect 'joined \(player [0-9]+' 30
expect_peer 'trade: applied with player [0-9]+: gave 0 stacks and 0 eddies, took 0 stacks and 100 eddies' 30
expect 'trade: every trade answered: none kept with our save' 10
happened "$(since | grep -c 'trade: every trade answered' || true)" 'trade settled another evening'
query after money
expect_changed "$later" "$after" same
reject 'watchdog: game thread silent'
# Saving is on for this run alone.
$game stop >/dev/null
