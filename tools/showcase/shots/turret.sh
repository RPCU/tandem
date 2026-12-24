# Shot 15 (5 to 6 s kept, split screen, only if there is time): Nova takes control of a sentry turret from where it stands and pans it; on Rook's screen, beside the turret, the turret turns as Nova aims; both screens recorded at once
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
# As pair-remote-turret (passed 2026-12-21): the takeover by command
# ("remote turret": the remote view the game's Take Control gives), the
# aim by the pilot's right stick, the copy on Rook's game following where
# it points. No fire (a remote turret's shots on the copy are not
# checked in game). No TURRET_AT spot yet: at_device looks for a sentry
# within 60 m; a take where the turret is out of Rook's view is not used.
showcase_session
at_device TURRET_AT sentry 0 60
cmd device near sentry
expect 'devices: nearest sentry [0-9a-f]+ [A-Za-z]+ at ' 10
turret=$(since | grep -oE 'nearest sentry [0-9a-f]+' | tail -1 | cut -d' ' -f3)
read -r tx ty tz < <(since | grep -oE 'nearest sentry .*; at \([-0-9.]+, [-0-9.]+, [-0-9.]+\)' | tail -1 | sed -E 's/.*at \(([-0-9.]+), ([-0-9.]+), ([-0-9.]+)\)$/\1 \2 \3/')
note "the turret: $turret at $tx $ty $tz"
# Rook 5 m from the turret, facing it.
stand=$(awk -v x="$tx" -v y="$ty" -v z="$tz" 'BEGIN { printf "%.2f %.2f %.2f\n", x + 5, y, z }')
pat "$stand $(yaw_to "$stand" "$tx $ty $tz")"
pause 4 # settle: Rook at its spot, the turret in its view
mark
pmark
pan=$(
  pilot_file nova-pan <<P
limit 20
stick right 1 0 1.2
wait 0.5
stick right -1 0 2.4
wait 0.5
stick right 1 0 1.2
P
)
rec_start ours partner
pause 1 # lead-in: the turret still on Rook's screen
cmd remote turret
expect "remote: our V takes control of turret $turret" 5
expect "turrets: our V holds $turret: where it points said to the others" 5
expect_partner "turrets: $turret is in player [0-9]+.s hands: our copy follow" 10
pilot_bg ours "$pan"
wait $! || true
pause 1
rec_stop
cmd remote off
expect 'remote: our V is back in its body' 5
expect_partner "turrets: $turret is out of player [0-9]+.s hands" 10
