# Start a new co-op game (main menu): the game's own New Game, then hosting once the new V's world loads, its join code on screen, and the mock player joins by it. Through the harness's own relay on this machine (relay_here; RELAY=HOST:PORT another)
# spends the game: the new V's world (its lifepath start, the Watson lockdown) is no test save; saves = off keeps the instance's save untouched, and the next scenario's start loads it again
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-22 23:45 (instance a)
ensure host
relay_here
ini="$dir/red4ext/plugins/tandem/tandem.ini"
old=$(remote "sed -n 's/^relay *= *//p' '$ini'" | head -1)
cmd coop set relay "$RELAY"
cmd exit menu
expect 'exit: to the main menu' 15
# The main menu up, its saves read again after its world came (a pick
# taken while it reads them loads nothing: coop-campaign-open).
mark
# (On 2.51 the menu reads its saves before its world line, which a second
# exit did not log at all: the read is the menu's sign.)
expect 'campaign: reading the metadata of [0-9]+ save' 30
await 'main menu world: not a game' 10 >/dev/null || note "no main menu world line"
menu_up
cmd coop menu host
expect 'coop: main menu page host:.*Start a new co-op game' 15
cmd coop pick start a new co-op game
expect 'coop: main menu: a new game, the session \(role 1\) starts as its world loads' 10
# The game's own pages, each with its default (tools/scenario.sh new_game).
new_game "start a new co-op game"
mark
loaded 'session: starting as host on UDP 27450' 900
# Hosted from the co-op menu: a co-op campaign, its world noted.
expect 'campaign: this world is a co-op campaign' 30
expect 'coop notice: Co-op join code: [0-9A-Z-]+, copied: .*\[Session-CodeCopied\]' 120
code=$(since | sed -n 's/.*coop notice: Co-op join code: \([0-9A-Z-]*\), copied: .*\[Session-CodeCopied\].*/\1/p' | tail -1)
shot coop-new-host
peer join --code "$code" --relay "$RELAY" --mode front --body male
expect 'joined \(player [0-9]+' 30
note 'the new V is in its lifepath start: the game is spent (the next scenario restarts it on the test save)'
cmd coop set relay "$old"
