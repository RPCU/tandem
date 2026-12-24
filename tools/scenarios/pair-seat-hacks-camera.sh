# Two games: the partner's V, our passenger, quickhacks a surveillance camera from its seat with the game's own panel; the hack reaches our game as one on foot
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# vehicle-combat.md, "Quickhacks from the passenger's seat".
# Where: SEAT_CAMERA_AT ("X Y Z YAW", required): a street with a camera in
# sight within 40 m of a parked car (`device find SurveillanceCamera 200`
# from a street lists them).
# To look at: pair-seat-hacks-camera (both screens): the panel over the camera.
[ -n "${SEAT_CAMERA_AT:-}" ] || fail "SEAT_CAMERA_AT: no street with a camera named"
ensure host
at "$SEAT_CAMERA_AT"
partner_join
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
pmark
mark
pcmd vehicle ride
expect_partner 'seat hacks: our V rides with player 1: the scanner slows no time' 10
pause 2 # settle: the seat's entry animation ends (no line says it)
await_pvalue pworld = running 15 world
pgame pilot run tools/pilot/routines/seat-hack-camera.pilot >"$out/pilot-camera.log" 2>&1 &
hacker=$!
pause 3 # settle: the panel is up before the screenshots
shotpair pair-seat-hacks-camera
wait "$hacker" || fail "the partner's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-camera.log" | tail -2 | tr '\n' ' ')"
expect_partner 'test query: scan = scanner on, target SurveillanceCamera [0-9]+ [0-9.]+ m, panel open, slowed false, rides true' 5
expect_partner 'devices: [0-9a-f]+ [A-Za-z]+ changed here .*: asked of the host' 30
expect 'devices: player [0-9]+ operated [0-9a-f]+' 10
happened "$(psince | grep -cE 'devices: [0-9a-f]+ [A-Za-z]+ changed here .*: asked of the host' || true)" 'hack of a camera begun from the seat'
pquery pseat_now mounted player 1
expect_value "$pseat_now" '~' ' seat_front_left '
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
