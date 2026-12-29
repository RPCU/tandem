# As trade-crash with unique items: our pistol against the host's jacket, the game killed before its V's record says so; back in the session, the pistol has left our V and the jacket is there, once each
# shellcheck shell=bash disable=SC2317,SC2154
# docs/architecture/trade.md, "Which item": an id made again from record and
# seed never found the pistol, so nothing moved, or it was given and kept.
ensure join host_world=on
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
allow_fallback "host entry"
mark
peer host --mode front --body female --trade-offer --trade-accept --trade-give 'Items.Jacket_01_rich_01#777001' --host-world watson_prolog_lock=1
expect 'in the session as player' 30
expect 'host world: the host.s world applies here now' 20
cmd trade own Items.Preset_Lexington_Default 777002
expect 'trade: own Items.Preset_Lexington_Default seed 777002: true' 10
pause 7 # settle: a record on disk that holds the pistol (every 5 s)
query guns item Items.Preset_Lexington_Default
query jackets item Items.Jacket_01_rich_01
expect 'trade: .* asks us to trade' 40
cmd trade accept
expect 'trade: table open with' 10
expect 'trade: .* side: 1 stacks, 0 eddies, asks 0' 10
cmd trade give Items.Preset_Lexington_Default
expect 'trade: give Items.Preset_Lexington_Default x1: true' 10
cmd trade still
expect 'trade: our V.s record is written no more' 10
cmd trade agree
expect 'trade: we agree to the table: .*said once our V.s record is written' 10
expect_peer 'trade: player [0-9]+ agrees: so do we' 10
expect 'trade: applied with .*: gave 1 stacks and 0 eddies, took 1 stacks and 0 eddies' 15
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
expect 'trade: settled at our return: 1 stacks and 0 eddies given now \(0 short\)' 10
query gone item Items.Preset_Lexington_Default
expect_changed "$guns" "$gone" -1
query got item Items.Jacket_01_rich_01
expect_changed "$jackets" "$got" +1
expect_peer 'trade: applied with player [0-9]+: gave 1 stacks and 0 eddies, took 1 stacks and 0 eddies' 15 "$peer_log" "$back"
pause 4 # settle: a commit is said again each second until answered
at_most 1 'trade: a trade left before its end'
expect_value "$(tail -n +$((back + 1)) "$peer_log" | grep -c 'trade: applied with player' || true)" = 1
query again item Items.Preset_Lexington_Default
expect_changed "$gone" "$again" same
happened "$(since | grep -c 'trade: a trade left before its end' || true)" 'trade a crash cut off'
reject 'watchdog: game thread silent'
