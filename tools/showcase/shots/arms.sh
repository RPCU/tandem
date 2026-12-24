# Shot 12 (8 to 10 s kept): Rook's mantis blades out, two swings in the air, put away; then Rook walks up to a ganger, grabs it and takes it down without killing it (the game's non-lethal takedown); filmed from Nova's eyes
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
# As pair-arms (passed 2026-12-21): the blades put in by "test arms" (the
# game's own cyberware, installed and drawn; set up, said in shots.txt),
# the swings by the pilot's trigger. The takedown is the game's own grab
# and its non-lethal choice ("takedown grab" / "nonlethal", what the
# prompts pick), accepted by Nova's game, which runs the ganger: the
# game's animation, nothing gorier (the blades away before the grab).
place=${PLACE:-test-field}
showcase_session
at "$place"
# Rook 4 m ahead and 1.5 m to the right, facing Nova's left.
pat "$(offset "$place" 4.0 1.5 "$(awk -v y="$(spot "$place" | awk '{ print $4 }')" 'BEGIN { print y + 60 }')")"
pcmd test stamina full
pause 3 # settle: Rook's puppet at its spot on our game
mark
pmark
# The ganger first, neutral, ahead of Nova (its proxy on Rook's game).
cmd npc spawn 1
pause 4 # settle: the ganger spawned and its proxy on Rook's game; no line shows the proxy
swing=$(
  pilot_file rook-swing <<P
limit 20
needs veh == 0
until weapon == 1 timeout 8
wait 0.8
trigger rt 1 0.15
wait 0.9
trigger rt 1 0.15
wait 1.2
P
)
grab=$(
  pilot_file rook-grab <<P
limit 40
needs veh == 0
act target proxy
check tid != 0
walk target within 1.6 pace walk timeout 20
act takedown grab
until takedown != 0 timeout 6
wait 1.5
act takedown nonlethal
until tdead == 1 timeout 15
wait 1
P
)
rec_start ours
pause 1 # lead-in: Rook standing, the ganger by Nova
pcmd test arms Items.MantisBlades
expect_partner 'test arms: Items.MantisBlades \(Cyb_MantisBlades\) installed and drawn' 13
await_value held '~' '^Items.MantisBlades ' 10 held puppet
pilot_bg partner "$swing"
wait $! || true
pcmd test arms holster
await_value holstered '~' '^none ' 13 held puppet
pilot_bg partner "$grab"
rook=$!
expect_partner 'takedowns: host accepted our grab on [0-9]+' 25
expect_partner 'takedowns: host accepted our (knockout|takedown) on [0-9]+' 15
wait "$rook" || true
pause 2 # the ganger down, Rook getting up
rec_stop
cmd npc spawn clear
expect 'npc spawn clear: [0-9]+ test body\(ies\) deleted' 5
