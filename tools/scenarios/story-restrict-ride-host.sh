# As host: our seat's restrictions in a quest's ride (NoDriving, VehicleBlockExit) make our moment and are never put on a guest
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# Not run in game (written offline 2026-12-13: docs/architecture/story-audit.md, finding 1).
# `story restrict on REC` stands in for a quest's restriction node, as in
# story-restrict-host. A guest following the host's ride in a car of its
# own wore these and could not drive it.
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
expect 'joined \(player [0-9]+' 20
expect 'puppet [0-9]+: controller handed to the engine' 30
cmd story restrict on GameplayRestriction.NoDriving
cmd story restrict on GameplayRestriction.VehicleBlockExit
pause 2 # settle: the host's scan, four times a second
cmd story restrict
# Our moment, and nothing said to the guests.
expect 'story: restrictions: host moment true' 5
expect 'spectate: our V is in a scripted moment \(reasons 2:' 5
# A rule on the place beside them is shared alone.
cmd story restrict on GameplayRestriction.NoJump
expect 'story: our restrictions for the guests \(tier [0-9]+\): GameplayRestriction.NoJump[[:space:]]*$' 5
expect_peer 'story restrictions: 1 on player 1' 5
cmd story restrict off GameplayRestriction.NoJump
cmd story restrict off GameplayRestriction.VehicleBlockExit
cmd story restrict off GameplayRestriction.NoDriving
expect 'story: our restrictions lifted' 5
expect 'spectate: our moment is over' 10
reject 'story: our restrictions for the guests .*GameplayRestriction.NoDriving'
reject 'story: our restrictions for the guests .*GameplayRestriction.VehicleBlockExit'
reject 'watchdog: game thread silent'
