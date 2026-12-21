# As a guest 400 m from the host with a second guest beside us: our area is ours, so our turrets speak for it; the other guest's copy locking its V is passed to us by the host, our turret takes its puppet and its shots reach that guest in our name
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instance c)
# devices.md, "A device's fire" (v56: devices::TurretSpeaker, RouteFire).
# Where: TURRET_AT (as turret-guest: a "sentry" within 200 m; unset:
# find_spot sentry 0 200). The mock host stands 400 m away (region mode, no
# NPCs); the second mock guest (peer2, region mode) stands 3 m beside V and
# says its copy of the turret locked its V 8 s in, lost 6 s later.
# To look at: our turret turning to the second guest's puppet and firing
# at it.
ensure join
at_device TURRET_AT sentry 0 200
mark
cmd device near sentry
expect 'devices: nearest sentry [0-9a-f]+ SecurityTurretControllerPS at ' 10
turret=$(since | grep -oE 'devices: nearest sentry [0-9a-f]+' | tail -1 | awk '{ print $4 }')
note "turret $turret"
moved device goto sentry
expect "devices: at sentry $turret SecurityTurretControllerPS: " 10
cmd device hostile sentry
expect "devices: hostile $turret SecurityTurretControllerPS at " 10
pause 2 # settle: its Friendly Mode undone (no line shows it, and a hack may stay)
# On, before the session (ours alone then): a save may hold it off, and a
# turret off takes nobody (TandemEngage: "takes its puppet (false)",
# "at sentry ...: off" 2026-12-20; turret-guest turns it on too).
cmd device on sentry
expect "devices: on $turret SecurityTurretControllerPS at " 10
await_value state '~' '^on, ' 13 device "$turret" state
query here position
read -r x y z _ <<<"$here"
peer host --name far --mode region --region-far 400 --region-walk-at -1 --region-npcs 0 --body female
expect 'in the session as player' 30
expect 'regions: linked with nobody: our world is our own' 20
# The second mock joins the first, the host, here (the game joins it too).
peer2 join 127.0.0.1:27450 --name beside \
  --mode region --region-at "$(awk -v x="$x" 'BEGIN { print x + 3 }'),$y,$z" --region-far 0 \
  --region-walk-at -1 --region-npcs 0 --body male --turret-seen "$turret@8"
expect 'beside joined \(player [0-9]+' 30
expect 'controller handed to the engine' 30
# Linked with the second guest alone: our area, the lower id's (ours).
expect 'regions: linked with player [0-9]+ \(leader: player [0-9]+\)' 20
expect_peer2 "turret $turret: our copy has our V \\(--turret-seen\\)" 20
# Passed on to us, the speaker of our area: our turret takes its puppet.
expect "turrets: player [0-9]+'s copy of $turret has its V: our turret takes its puppet \\(true\\)" 10
expect "turrets: our turret $turret fires at [0-9a-f]+: told to the guests" 15
shot turret-speaker
# Its shots reach the second guest in our name, the host's in nobody's.
expect_peer2 "turret $turret: player [0-9]+'s (turns to|fires at) target kind 3 id [0-9]+" 10
expect_peer2 "turret $turret: our copy lost our V" 15
expect "turrets: player [0-9]+'s copy of $turret lost its V: our turret lets its puppet go" 10
reject 'its V; no puppet of that player yet'
reject 'watchdog: game thread silent'
