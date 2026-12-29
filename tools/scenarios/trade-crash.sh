# As a guest in the host's world, a trade committed and applied, the game killed before its V's record says so: started again and back in the session, the same trade is settled once, 100 eddies given and two components taken
# shellcheck shell=bash disable=SC2317,SC2154
# docs/architecture/trade.md, "Settled at the return": until 0.5.0 our V came
# back with its eddies and without the components, and the host had both.
ensure join host_world=on
# The V as its save has it (hostworld-crash says why).
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
allow_fallback "host entry"
mark
peer host --mode front --body female --trade-offer --trade-accept --trade-give Items.CommonMaterial1:2 --host-world watson_prolog_lock=1
expect 'in the session as player' 30
expect 'host world: the host.s world applies here now' 20
query cash vitem cash 500
expect_value "$cash" = given
pause 7 # settle: a record on disk that holds those eddies (every 5 s)
query items item Items.CommonMaterial1
query money money
expect 'trade: .* asks us to trade' 40
cmd trade accept
expect 'trade: table open with' 10
expect 'trade: .* side: 1 stacks, 0 eddies, asks 0' 10
cmd trade money 100
# From here the record is written for our agreement alone: what the kill
# finds is a trade agreed to, not one applied.
cmd trade still
expect 'trade: our V.s record is written no more' 10
cmd trade agree
expect 'trade: we agree to the table: .*said once our V.s record is written' 10
expect_peer 'trade: player [0-9]+ agrees: so do we' 10
expect 'trade: applied with .*: gave 0 stacks and 100 eddies, took 1 stacks and 0 eddies' 15
# The host's side waits for our answer, which our record's write gives.
pause 2
reject_peer 'trade: applied with player'
reject 'watchdog: game thread silent'
# The crash; the host plays on.
$game stop >/dev/null
# (The host's log from here: its side goes while ours is still being read, and
# ensure moves the mark past it.)
back=$(wc -l <"$peer_log")
mark
ensure join host_world=on
expect 'in the session as player' 180
expect 'host world: the host.s world applies here now' 60
expect 'trade: a trade left before its end: ours, applied now' 60
expect 'trade: settled at our return: 0 stacks and 100 eddies given now \(0 short\)' 10
expect 'trade: applied with .*, took 1 stacks and 0 eddies' 10
query got item Items.CommonMaterial1
expect_changed "$items" "$got" +2
query paid money
expect_changed "$money" "$paid" -100
# Theirs too, once each.
expect_peer 'trade: applied with player [0-9]+: gave 1 stacks and 0 eddies, took 0 stacks and 100 eddies' 15 "$peer_log" "$back"
pause 4 # settle: a commit is said again each second until answered
at_most 1 'trade: a trade left before its end'
expect_value "$(tail -n +$((back + 1)) "$peer_log" | grep -c 'trade: applied with player' || true)" = 1
query again item Items.CommonMaterial1
expect_changed "$got" "$again" same
reject 'watchdog: game thread silent'
