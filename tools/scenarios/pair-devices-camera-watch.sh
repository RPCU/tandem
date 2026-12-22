# Two games: the partner's copy of an enemy camera locks the partner's V; our camera feeds our security system with the partner's puppet while it watches, and stops once it lets go
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# Where: DEVICES_AT (a fixture or "X Y Z": an enemy's camera within 40 m;
# default h11-basement, the Tyger Claws' cameras, hostile unless the gig is
# done).
# To look at: the partner's camera turns red on it; our NPCs of that
# security system go where the partner's V is (its puppet), not only where
# it stood at the alarm.
ensure host
at "${DEVICES_AT:-h11-basement}"
# The save holds h11's camera off (devices-camera), and a run before may
# have left it friendly: hostile, then on, before the partner joins (its
# copy hears both at its join). Off, its copy locked nothing: "gates: on
# false" (2026-12-21).
cmd device hostile camera
pause 2 # settle: its Friendly Mode undone before the on (no line shows it)
cmd device on camera
await_value state '~' '^on, ' 12 device camera state
partner_join
cmd device near camera
expect 'devices: nearest camera [0-9a-f]+ [A-Za-z]+ at ' 10
camera=$(since | grep -oE 'nearest camera [0-9a-f]+' | tail -1 | cut -d' ' -f3)
note "the camera: $camera"
cmd where
expect 'where: [-0-9.]+ ' 5
read -r x y z < <(since | grep -oE 'where: [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $2, $3, $4 }')
pat "$(awk -v x="$x" 'BEGIN { print x + 1.0 }') $y $z"
pnear camera "$camera"
await_pvalue pstate '~' '^on, ' 10 device "$camera" state
mark
pmark
# The partner's copy locks its V: said to us, and its alarm raised.
pcmd turret camera
expect_partner "turrets: camera $camera locks our V" 10
expect_partner "turrets: our copy of camera $camera has our V: said to the host" 10
expect "turrets: player [0-9]+'s copy of camera $camera has its V: ours feeds our security system with its puppet" 10
# Once our system is in combat (the partner's alarm), fed once a second.
await_value alarm = COMBAT 20 device camera alarm
expect "turrets: camera $camera feeds player [0-9]+'s puppet to our security system" 10
shot pair-camera-watch
# The partner walks off: its camera follows it no more, ours stops. To a
# fixture, not an offset: 60 m east of the basement at its depth is under
# the street (the partner fell to -111 and the game put it back where it
# stood, "did not hold", 2026-12-21). There the partner is apart from the
# host and speaks for its turrets: that change says its watch lost (it was
# cleared unsaid, 2026-12-21); the parenthesis names which way it went.
pat kabuki-market
expect_partner "turrets: our copy of camera $camera lost our V \\([a-z' ]+\\): said to the host" 30
expect "turrets: player [0-9]+'s copy of camera $camera lost its V" 10
reject 'watchdog: game thread silent'
