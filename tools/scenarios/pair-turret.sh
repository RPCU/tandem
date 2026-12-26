# Two games: the host's turret fires at the partner's V: the partner's copy locks it, says so, and fires the host's shots for real; turned friendly by the partner it fires at nobody on either game
# shellcheck shell=bash disable=SC2317,SC2154
# save: sentry
# needs two games
# regression: passed in game 2026-11-28 (#153)
# Where: TURRET_AT (a fixture or "X Y Z": a sentry, a security turret that
# is not the police's, within 40 m, as `device friendly` and the query
# take it; unset: found in game, find_spot sentry 10 40).
# To look at and listen to: both copies of the turret turn to the partner's
# V together and fire with their sounds; the partner is hurt by its own
# copy's shots only; green and silent on both once turned.
ensure host
# (The yard by arasaka-park, its sentry 10 to 40 m off: the search from the
# fixtures found none in 10 minutes, 2026-12-25.)
TURRET_AT=${TURRET_AT:-turret-yard}
at_device TURRET_AT sentry 10 40
mark
cmd device near sentry
expect 'devices: nearest sentry [0-9a-f]+ [A-Za-z]+ at ' 10
turret=$(since | grep -oE 'nearest sentry [0-9a-f]+' | tail -1 | cut -d' ' -f3)
note "the turret: $turret"
# Hostile and on before the session, as turret-host: the spot's sentry
# reads "off, friendly" in both saves (2026-12-05: host and partner, gates
# `on false, turned true`, attitude friendly), and a turned or switched-off
# turret takes nobody: taken or refused hung on what ran before in that
# game (taken b28, b30; refused b29, b32 and 2026-12-05). The partner's
# copy gets the host's state with the join.
cmd device hostile sentry
expect "devices: hostile $turret [A-Za-z]+ at " 10
pause 2 # settle: its Friendly Mode undone (no line shows it)
cmd device on sentry
expect "devices: on $turret [A-Za-z]+ at " 10
partner_join
cmd where
expect 'where: [-0-9.]+ ' 5
read -r x y z < <(since | grep -oE 'where: [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $2, $3, $4 }')
pat "$(awk -v x="$x" 'BEGIN { print x + 2.0 }') $y $z"
pquery pstate device "$turret" state
expect_value "$pstate" '~' '^on, '
case $pstate in *friendly*) fail "the partner's copy of $turret is friendly: $pstate" ;; esac
mark
pmark
# The partner's copy takes the partner's V: said, the host's turret takes
# its puppet and fires; the partner's copy fires those shots at its V.
# Asked again while refused: the partner's copy, streamed in by its V's
# teleport a second before, refused it in b29 and b32 (`follows a target
# false`) and took it in b28 and b30; the line now says which gate held.
for _ in 1 2 3 4; do
  pcmd turret provoke
  psince | has -E "turrets: $turret takes our V as a target: true" && break
  pause 3 # settle: the copy's own first ticks before it is asked again; its refusal line says why
done
expect_partner "turrets: our copy of $turret has our V: said to the host" 15
expect "turrets: player [0-9]+'s copy of $turret has its V: our turret takes its puppet \\(true\\)" 10
expect "turrets: our turret $turret fires at [0-9a-f]+: told to the guests" 20
expect_partner "turrets: the host's turret $turret fires at our V: our copy's real shot" 10
reject_partner "turrets: the host is silent about $turret"
shot pair-turret-firing
# Turned friendly by the partner: no V is its target on either game.
mark
pmark
pcmd device friendly sentry
expect "devices: player [0-9]+ operated $turret" 10
expect "devices: $turret [A-Za-z]+ turned for every V here: " 10
await_value target '~' '^(none|other)$' 14 device sentry target
pquery ptarget device sentry target
expect_value "$ptarget" '~' '^(none|other)$'
compare devices "$turret"
# Back to its own side for the next test.
pcmd device hostile sentry
expect "devices: $turret [A-Za-z]+ back to its own attitude for every V here" 15
reject 'watchdog: game thread silent'
