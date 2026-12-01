# As a guest: our copy of a turret never fires on its own; it draws the mock host's turret's aim and shots, and fires for real at our V only on the host's word
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-28 (#153)
# Where: TURRET_AT (a fixture or "X Y Z": a security turret we follow, a
# "sentry", within 200 m: V goes beside it, and `turret provoke` makes it
# take V; unset: find_spot sentry 0 200; the police's are not followed, as
# turret-host). V is shot at: the test reset's god mode keeps it alive.
# To look at: `turret shot` first: the copy turns to what V looks at and one
# tracer leaves its barrels. Then the copy locks V, stays silent for half a
# second (the host's word on its way), and fires ten shots at V with its
# own tracers and sounds; V's health falls by our own game's hits.
ensure join
at_device TURRET_AT sentry 0 200
# Beside it first: find_spot stops within 200 m of it, and every command
# but near and goto looks only 40 m around V ("no sentry within 40 m",
# regr 2026-12-01).
mark
cmd device near sentry
expect 'devices: nearest sentry [0-9a-f]+ SecurityTurretControllerPS at ' 10
turret=$(since | grep -oE 'devices: nearest sentry [0-9a-f]+' | tail -1 | awk '{ print $4 }')
note "turret $turret"
moved device goto sentry
expect "devices: at sentry $turret SecurityTurretControllerPS: " 10
# A run before may have left it friendly (this game keeps it; a turned
# turret takes nobody, not even when provoked: regr2-a 2026-11-29, "off,
# friendly"): hostile again, before the session.
cmd device hostile sentry
expect "devices: hostile $turret SecurityTurretControllerPS at " 10
peer host --mode idle --body female --turret-shots 10 --device-answer on
expect 'in the session as player' 30
mark
# On: a save may hold it off; the host says yes.
cmd device on sentry
expect "devices: on $turret SecurityTurretControllerPS at " 10
await_value state '~' '^on, ' 13 device "$turret" state
# The levers alone: the host's aim and one drawn shot on our copy.
cmd turret shot
expect "turrets: $turret draws a shot there \(drawn [1-9]" 5
shot turret-guest-drawn
# Our copy locks our V (made to: V may be out of its sight): said to the host, which fires at us through it.
cmd turret provoke
expect "turrets: $turret takes our V as a target: true \(followed true" 5
expect "turrets: our copy of $turret has our V: said to the host" 10
query target device sentry target
expect_value "$target" = V
expect_peer "turret $turret: player [0-9]+'s copy has the V of player [0-9]+" 10
expect "turrets: the host's turret $turret fires at our V: our copy's real shot" 10
shot turret-guest-fire
expect_peer "turret $turret: follows nobody" 15
# The mock host then says nothing more of it: left to our own game.
expect "turrets: the host is silent about $turret: our copy fires on its own" 10
cmd turret
expect 'turrets: [0-9]+ spoken of; shots told 0, drawn [0-9]+, real at our V [1-9]' 5
reject 'watchdog: game thread silent'
