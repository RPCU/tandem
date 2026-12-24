# Quickhacks through a partner's optics (remote-views.md): as a guest, our V looks through the mock host's eyes over its replayed NPCs and quickhacks the one the view looks at (the targeting look-at on the view's ray): the upload goes to its owner, our deck pays
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instance a)
ensure join
host_world recordings/npcs.rec --mode idle --body male --link auto
expect 'in the session as player' 30
expect 'puppet 6[0-9]{4}: controller handed to the engine' 30
expect 'comms: link with tandem-peer: [0-9] -> 3' 20
# The host's V is far at first (2100 m, 2026-12-20) and comes to ours: its
# optics are asked for once it is within reach.
await 'hud: player [0-9]+ "tandem-peer" .* [0-9]{1,3} m, ' 30 >/dev/null || fail "the host's V never came within reach of ours"
cmd optics look tandem-peer
expect "optics: looking through tandem-peer.s optics \(player [0-9]+\), our V held where it stands" 5
expect 'optics: watching through the partner.s camera \(fov [0-9.]+\)' 10
expect 'optics: the look-at follows the optics view' 15
# What the view looks at, quickhacked with our deck (needs the hack in the
# deck and the RAM): its owner runs it.
cmd optics hack QuickHack.OverheatLvl1Hack
expect 'optics hack: QuickHack.OverheatLvl1Hack on [0-9]+, [0-9.]+ m from our V' 5
expect 'hacks: our upload of QuickHack.OverheatLvl1Hack on proxy [0-9]+ sent to (the host|its owner)' 10
expect_peer 'player [0-9]+ uploads 0x[0-9a-f]+ on npc [0-9]+' 10
query head optics head
expect_value "$head" '~' '^hidden [1-9][0-9]* still shown 0$'
cmd optics off
expect 'optics: our own eyes again' 5
reject 'watchdog: game thread silent'
