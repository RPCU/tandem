# A partner's eyes on its puppet: gold on a holocall, blue while it scans, red while its quickhack uploads to an NPC or to a device, dark in between and at once when it goes down
# shellcheck shell=bash disable=SC2317
# The effects are the game's own, on every person of its (research presence.md
# §13.529). To look at (presence-eyes-*), 1 m from its face: both eyes, the
# right colour, in the eyes and not before them. By day, and once at night
# (our game's clock put there by hand first; SHOTS names the stills).
# Seed 1 wears nothing on its head or face.
ensure host
cmd god on
cmd weather mod 24h_weather_sunny
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
# Our V looks at its face, before anything glows: an upload lasts 1.5 s.
faces() {
  expect 'controller handed to the engine' 30
  aim_at_partner ours tandem-peer
}
cmd npc spawn 1
expect 'npc spawn: 1 ganger' 10
pause 3 # settle: the ganger in the world before the join (no line shows it)
# The call from 8 to 18 s, the scanner from 22 to 28, an upload each 10 s.
peer join "$address" --mode front --ahead 1 --body female --seed 1 --call-at 8 --scan-at 22 --sandevistan-for 6
faces
expect "eyes: player [0-9]+'s glow, eye_glow_gold" 30
shot "${SHOTS:-presence-eyes}"-call
expect "eyes: player [0-9]+'s glow no more[^,]*$" 15
expect "eyes: player [0-9]+'s glow, eye_glow_blue" 15
shot "${SHOTS:-presence-eyes}"-scan
mark
expect "eyes: player [0-9]+'s glow no more[^,]*$" 15
pkill -x tandem-peer || true
expect 'marker: player [0-9]+ removed' 45
mark
# A hack, and one down with its eyes on: dark at once.
peer join "$address" --mode front --ahead 1 --body male --seed 1 --hack-npcs 5 --call-at 20 --go-down 24
faces
expect "eyes: player [0-9]+'s glow, eye_glow_red" 30
shot "${SHOTS:-presence-eyes}"-hack
expect "eyes: player [0-9]+'s glow no more[^,]*$" 10
expect "eyes: player [0-9]+'s glow, eye_glow_gold" 30
expect "eyes: player [0-9]+'s glow no more, at once" 20
shot "${SHOTS:-presence-eyes}"-down
pkill -x tandem-peer || true
expect 'marker: player [0-9]+ removed' 45
mark
# At a device (nothing but its V's own word says it), and ours at one, as the
# wheel runs it: the partner is told while the bar is on it.
at_device EYES_AT tv 2 30
peer join "$address" --mode front --ahead 1 --body female --seed 1 --upload-at 8 --sandevistan-for 5
faces
expect "eyes: player [0-9]+'s glow, eye_glow_red" 30
shot "${SHOTS:-presence-eyes}"-device
expect "eyes: player [0-9]+'s glow no more[^,]*$" 10
reject 'time: slowed by player'
cmd device upload tv
expect 'devices: upload to [0-9a-f]+ [A-Za-z]+ at [0-9.]+ m: [0-9.]*[1-9][0-9.]* s, by our V' 5
expect_peer 'player 1: time abilities 0x10 \(world speed 1.00\)' 5
expect_peer 'player 1: time abilities 0x0 ' 15
pkill -x tandem-peer || true
expect 'marker: player [0-9]+ removed' 45
happened 5 "glows of a partner's eyes"
cmd god off
reject 'watchdog: game thread silent'
