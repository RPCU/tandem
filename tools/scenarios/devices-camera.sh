# A camera the other player hacks: turned friendly here too, and switched off for everyone
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-22 (sweep)
# Where: DEVICES_AT (a fixture or "X Y Z": a surveillance camera within 40 m;
# default h11-basement, testing.md "Fixtures").
# To look at: the camera's cone turns from red to green (friendly), then it
# hangs its head (off); it no longer fills V's detection meter.
ensure host
at "${DEVICES_AT:-h11-basement}"
# A run before may have left the camera friendly (this game keeps it): back
# to hostile before the other player joins (it would answer that change,
# and its hack below would change nothing), and off (h11's save holds it
# off), so that V's switching it on below is a change. The host's session
# records both: the other player hears them at its join, set, not played.
cmd device hostile camera
pause 2 # settle: its Friendly Mode undone before the off (no line shows it; a hack may stay: below)
cmd device off camera
await_value state '~' '^off, ' 12 device camera state
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male --device-answer friendly,hacked --device-after 3
expect 'joined \(player [0-9]+' 20
cmd device
expect 'devices: [0-9]+ followed, [1-9][0-9]* in our world' 10
cmd device near camera
expect 'devices: nearest camera [0-9a-f]+ SurveillanceCameraControllerPS at ' 10
shot devices-camera-before
mark
# V switches it on (a change the session hears, played: a tell would add
# nothing, the session has it since the commands above), the other player
# hacks it.
cmd device on camera
expect 'devices: on [0-9a-f]+ SurveillanceCameraControllerPS at ' 10
expect_peer 'device [0-9a-f]+ \(0x[0-9a-f]+\): on, [a-z+]+, value -?[0-9]+ by player 1, played' 10
if since | grep -q 'devices: on .* SurveillanceCameraControllerPS at .*hacked+friendly'; then
  # (Then the other player's request is the session's state already: the
  # mock's endpoint does not send it.)
  note "the camera is hacked and friendly already (hostile did not undo it): its hack is not checked"
else
  expect_peer 'asked the host for device [0-9a-f]+ .*friendly.* \(--device-answer\)' 10
  expect 'devices: player [0-9]+ operated [0-9a-f]+' 10
  expect "devices: [0-9a-f]+ SurveillanceCameraControllerPS after player [0-9]+'s request: [a-z]+, [a-z+]*hacked\+friendly" 10
fi
shot devices-camera-friendly
# V switches it off: the other player's copy goes off too.
cmd device off camera
expect 'devices: [0-9a-f]+ SurveillanceCameraControllerPS is now off, ' 10
expect_peer 'device [0-9a-f]+ \(0x[0-9a-f]+\): off, [a-z+]+, value -?[0-9]+ by player 1, played' 10
shot devices-camera-off
reject 'watchdog: game thread silent'
