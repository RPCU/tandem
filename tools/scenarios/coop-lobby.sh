# The lobby list: the mock player hosts a public session on the relay; the main menu's Public sessions page lists it (its name, players, joinable) and joins it by its code; the game hosting with its Public session switch on is listed in turn, off it is not. Through the harness's own relay on this machine (relay_here; RELAY=HOST:PORT another)
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instance a)
ensure off campaign=closed
relay_here
ini="$dir/red4ext/plugins/tandem/tandem.ini"
old=$(remote "sed -n 's/^relay *= *//p' '$ini'" | head -1)
cmd coop set relay "$RELAY"
expect 'setting: relay = .* \(saved to tandem.ini\)' 10
peer host --relay "$RELAY" --public --name Rook --mode idle --body male
expect_peer 'join code [0-9A-Z-]+ \(relay' 30
expect_peer 'relay: lobby list: listed' 15
code=$(sed -n 's/.*join code \([0-9A-Z-]*\) (relay.*/\1/p' "$peer_log" | tail -1)
cmd exit menu anyway
expect 'exit: to the main menu' 15
mark
# (On 2.51 the menu reads its saves before its world line.)
expect 'campaign: reading the metadata of [0-9]+ save' 30
await 'main menu world: not a game' 10 >/dev/null || note "no main menu world line"
menu_up
# The page opened asks the relays; the walk answers within seconds.
cmd coop menu lobby
expect 'coop: main menu page lobby:' 15
pause 6 # settle: time-based: the walk of the list (one relay, a page or two) ends within its 5 s budget; no line says it
cmd coop lobby
expect 'coop: lobby: 1 session\(s\)' 10
expect "coop: lobby: session Rook 1/4 .* $code: joinable" 10
cmd coop menu shown
expect 'coop: main menu shows page lobby as built' 10
shot coop-lobby-page
mark
cmd coop pick rook
expect "coop: main menu: public session of Rook: by its code $code" 10
expect 'coop: main menu page save:' 15
cmd coop pick continue
loaded 'session: starting as join of code' 120
expect 'in the session as player [0-9]+' 60
expect_peer '\+ player [0-9]+ \(' 30
# Still listed with a guest in: the mock says its listing only when it
# changes (listed before the mark, 2026-12-21).
reject_peer 'relay: lobby list: (pending|refused)'
cmd coop leave
expect 'coop: left the session' 10
pkill -x tandem-peer || true
# The game hosts: listed only with its switch on, off by default.
mark
cmd coop host
expect 'session: starting as host on UDP 27450' 10
expect 'coop notice: Co-op join code: [0-9A-Z-]+, copied: .*\[Session-CodeCopied\]' 30
reject 'relay: our session goes on the lobby list'
cmd coop set lobby public
expect 'setting: lobby = public' 10
expect 'relay: our session goes on the lobby list' 10
expect 'relay: lobby list: our session is listed' 15
cmd coop set lobby private
expect 'relay: our session leaves the lobby list' 10
expect 'relay: lobby list: our session is not listed' 15
cmd coop leave
expect 'coop: left the session' 10
cmd coop set relay "$old"
# The co-op menu's choice lasts for the game's run: a fresh one next.
$game stop >/dev/null
