# Shot 6 (4.5 s kept): on a lit street, Nova goes down (the world kept on its screen, "You are down"), Rook walks up and revives it with the game's hold; filmed from Nova's eyes
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
# As pair-revive (passed 2026-12-23), the revive started as the game's
# own Revive choice (prompts press, as prompts-revive) once Rook has walked
# up: no teleport on screen (revive hold puts the reviver beside the body).
# (the coordinator, revive take 1: Rook's side too dark, looking at a
# dumpster with Nova cut off at the bottom; the first 8 s a far figure
# standing) On the call's lit street (kabuki-east-road): Rook starts on
# its call spot (18 m down it, its view back up the street on the shops;
# take 2: 25 m did not hold), Nova 6 m before it facing it, Rook already
# jogging in as Nova falls,
# its view on Nova and the shops behind; during the hold Rook looks down
# (eased) so the whole body and the bar are in its picture; up, both face
# each other 2 s, then run off the same way, back up the street.
place=${PLACE:-kabuki-east-road}
gap=${REVIVE_AT:-12}
showcase_session
# Nova mortal again (showcase_session's god mode keeps it from going down:
# "revive down" set its health to 0 and nothing followed, 2026-12-23).
cmd god off
cmd revive fresh
expect 'revive fresh: no recent revive' 5
pcmd revive fresh
yaw=$(spot "$place" | awk '{ print $4 }')
back=$(awk -v y="$yaw" 'BEGIN { print y + 180 }')
nova=$(offset "$place" "$gap" 0)
at "$nova"
pat "$(offset "$place" "$((gap + ${REVIVE_FROM:-6}))" 0 "$back")"
pause 3 # settle: Rook's puppet at its spot on our game
# Where Rook stops: 1.5 m from Nova, on its own side, facing it.
stand=$(offset "$place" "$(awk -v g="$gap" 'BEGIN { print g + 1.5 }')" 0.4)
stand="$(echo "$stand" | awk -v y="$(yaw_to "$stand" "$nova")" '{ print $1, $2, $3, y }')"
# Both run off this way once up: back up the street, past where Nova stood.
read -r ax ay _ <<<"$(offset "$place" -12 0)"
mark
pmark
rec_start ours partner # (the sixth cut: both views of the same moment, synced by their sound)
pause 0.6
# Rook on its way before Nova falls (never a statue waiting): straight
# along the street by the stick (take 2: the navmesh had no walk there).
read -r sx sy _ <<<"$stand"
read -r nx ny _ <<<"$nova"
approach=$(
  pilot_file rook-approach <<P
limit 14
walk $sx $sy within 1.0 pace jog timeout 10
face $nx $ny tolerance 10 timeout 2
P
)
pilot_bg partner "$approach"
walk=$!
pause 0.7
cmd revive down
expect 'revive: our V is down \(revivable\)' 10
expect_partner 'revive: [^ ]+ is down' 10
wait "$walk" || fail "Rook did not reach Nova (pilot-partner-rook-approach.log)"
pcmd prompts press
expect_partner 'prompts: revive pressed on [^ ]+: the game.s choice event' 5
expect_partner 'revive: our V kneels at the revive' 5
look=${REVIVE_LOOK:-0.3}
rook_hold=$(
  pilot_file rook-hold <<P
limit 6
wait 0.2
$(ease right 0 "-$look" 0.9)
P
)
pilot_bg partner "$rook_hold"
hold_p=$!
expect 'revive: our V is up at 40 %' 20
wait "$hold_p" || true
# Up: face to face for 2 s (Rook's eyes come back up to Nova, small
# eased corrections on both), then both turn the same way and run.
rook_after=$(
  pilot_file rook-after <<P
limit 12
$(ease right 0.04 "$look" 0.8)
wait 0.5
$(ease right -0.12 0.02 0.6)
wait 0.4
face $ax $ay tolerance 12 timeout 2.5
stick left 0 0.95
wait 3
stick left 0 0.4 0.3
stick left 0 0
P
)
nova_after=$(
  pilot_file nova-after <<P
limit 12
wait 0.3
$(ease right 0.1 0.05 0.7)
wait 0.7
$(ease right -0.08 0 0.5)
wait 0.2
face $ax $ay tolerance 12 timeout 2.8
stick left 0.05 0.95
wait 2.8
stick left 0 0.4 0.3
stick left 0 0
P
)
pilot_bg partner "$rook_after"
rook_p=$!
pilot_bg ours "$nova_after"
nova_p=$!
wait "$rook_p" || true
wait "$nova_p" || true
rec_stop
