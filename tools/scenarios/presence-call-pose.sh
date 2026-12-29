# Our V on a holocall is sent with its hand at its ear while it stands with nothing else to do: seen on the mock partner, which sends our own pose back; out at once with a weapon drawn, and at the call's end
# shellcheck shell=bash disable=SC2317
# (presence.md "Eyes".) To look at, 1.3 m from the partner's face
# (presence-call-pose-*): `before` the arms down; `call` the right hand's
# fingers at the right ear, the elbow low, not in the head nor the chest;
# `gun` and `after` no hand at the ear. Our own V's arm on our screen: as ever.
ensure host
cmd god on
cmd weather mod 24h_weather_sunny
cmd test arms holster
pause 4 # settle: our hands empty
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
peer join "$address" --mode front --ahead 1.3 --body "${BODY:-male}"
expect 'controller handed to the engine' 30
aim_at_partner ours tandem-peer
shot "${SHOTS:-presence-call-pose}-before"
mark
cmd presence call 12
expect 'pose stream: our V is on a call, its hands free: sent with its hand at its ear' 5
pause 1.5 # settle: the hand up (0.6 s), and back from the mock
shot "${SHOTS:-presence-call-pose}-call"
expect 'pose stream: our V is no longer sent in the call.s pose' 20
mark
cmd presence call 30
expect 'pose stream: our V is on a call, its hands free' 5
pause 1 # settle: the hand up
cmd test arms Items.MantisBlades
expect 'pose stream: our V is no longer sent in the call.s pose' 10
# The partner hears it: our V's hand is its game's to draw, not ours alone.
expect_peer 'player [0-9]+ holds 0x[0-9a-f]{6,} / 0x0' 10
pause 0.6 # settle: the hand down (0.2 s), and back from the mock
shot "${SHOTS:-presence-call-pose}-gun"
cmd test arms holster
expect 'pose stream: our V is on a call, its hands free' 15
cmd presence call 0
expect 'pose stream: our V is no longer sent in the call.s pose' 5
pause 1 # settle: the hand down
shot "${SHOTS:-presence-call-pose}-after"
happened 3 "calls our V was sent with its hand at its ear"
cmd god off
# Both still there: our game answers, and finds the partner's V before ours.
aim_at_partner ours tandem-peer
reject 'watchdog: game thread silent'
