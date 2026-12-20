# The host loads a save inside the session: the session goes on, the new world's scripts are told it again (the welcome, the guest), the guest's puppet comes back, the story is hosted anew and the host's records of its world are its new world's
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance a)
# research §13.349: every script system is new after a load and no player
# detach comes; before 2026-12-14 the host spawned no puppet for its guest
# and hosted no story after it (a play session's log of 2026-11-23).
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
expect 'puppet [0-9]+: controller attached' 30
mark
cmd test reload
expect 'test reload: loading our last save' 10
expect 'session: a world loaded inside the session: our scripts are new, told the session again' 120
# Our records of the world we publish are the old world's: the devices
# asked of the new one, our bags gone, the session's deaths and dead vendors
# forgotten (WorldRewound: our game and the guest hear it).
expect 'session: our old world.s records: [0-9]+ device\(s\) asked of our new world, [0-9]+ bag\(s\) of ours gone \([0-9]+ kept\), [0-9]+ death\(s\) up to [0-9]+ forgotten \(load 1\)' 10
expect 'ledger: the host.s save load 1: the deaths up to [0-9]+ and the dead vendors before it are forgotten' 10
expect_peer 'ledger: the host.s save load 1: the deaths up to [0-9]+ and the dead vendors before it forgotten' 15
expect 'session: our world anew, the welcome told again \(player 1, 1 other\(s\), 0 story message\(s\), [0-9]+ street vehicle\(s\) of the old world said gone\)' 10
expect 'story: hosting the story' 15
expect 'story: tandem-peer joins the story' 5
expect 'puppet [0-9]+: controller attached' 60
# Once our V is in its new world and its grace is over, the device record is
# the new world's (devices::Anew).
expect 'devices: our new world has answered for the old record: [0-9]+ device\(s\) kept' 30
reject 'session: starting as host'
reject 'watchdog: game thread silent'
