# A join that cannot work says why in words and leaves the player in their own world: an address where no game hosts is retried, then given up after a minute ("no answer"); a join code with no relay set is refused in the menu before any load; through the harness's relay a code nobody has is said to be no game's in the menu, before any load
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-28 (#165)
ensure off campaign=closed
ini="$dir/red4ext/plugins/tandem/tandem.ini"
old=$(remote "sed -n 's/^relay *= *//p' '$ini'" | head -1)
cmd coop set relay
cmd exit menu anyway
expect 'exit: to the main menu' 15
# The main menu up, its saves read again after its world came (a pick
# taken while it reads them loads nothing: coop-campaign-open).
mark
# (On 2.51 the menu reads its saves before its world line, which a second
# exit did not log at all: the read is the menu's sign.)
expect 'campaign: reading the metadata of [0-9]+ save' 30
await 'main menu world: not a game' 10 >/dev/null || note "no main menu world line"
menu_up
# Nobody hosts at this documentation address.
cmd coop join 192.0.2.1:27450
expect 'coop: main menu page save:' 15
cmd coop pick continue
expect 'session: the join arrives beside the host' 10
loaded 'session: starting as join of 192\.0\.2\.1' 120
expect 'coop notice: Can.t reach 192\.0\.2\.1:[0-9]+ yet .*\[Session-JoinRetrying\]' 120
expect 'join: given up on 192\.0\.2\.1:[0-9]+: no answer for a minute' 120
expect 'coop notice: Couldn.t join 192\.0\.2\.1:[0-9]+: .*\[Session-JoinGaveUp\]' 10
cmd coop status
expect 'coop: Not in a session' 10
shot coop-join-errors
# A join code with no relay in tandem.ini: refused in the menu, no load.
cmd exit menu anyway
expect 'exit: to the main menu' 15
# The main menu up, its saves read again after its world came (a pick
# taken while it reads them loads nothing: coop-campaign-open).
mark
# (On 2.51 the menu reads its saves before its world line, which a second
# exit did not log at all: the read is the menu's sign.)
expect 'campaign: reading the metadata of [0-9]+ save' 30
await 'main menu world: not a game' 10 >/dev/null || note "no main menu world line"
menu_up
cmd coop join K7Q-2M9
expect 'coop: main menu page save:' 15
cmd coop pick continue
expect 'coop: main menu: K7Q-2M9 not joined: a join code needs a relay \(popup\)' 10
pause 3 # settle: a code refused in the menu must start no join
reject 'session: starting as join'
# With a relay (the harness's own, relay_here): a code no session has, said
# in the menu before anything loads, and asked again.
relay_here
cmd coop set relay "$RELAY"
expect 'setting: relay = .* \(saved to tandem.ini\)' 10
mark
cmd coop join AAA-AAA
expect 'join code: asked of the relay before anything loads: no session has it' 15
expect 'coop: no game has the join code AAA-AAA: asking again' 10
pause 1 # settle: the popup drawn before the picture
shot coop-join-no-game
cmd coop pick continue
pause 3 # settle: a code no game has must start no join
reject 'session: starting as join'
cmd coop set relay "$old"
# The co-op menu's choice lasts for the game's run: a fresh one next.
$game stop >/dev/null
