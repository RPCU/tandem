# Shot 6 (4.5 s kept): Nova goes down (the world kept on its screen, "You are down"), Rook walks up and revives it with the game's hold; filmed from Nova's eyes
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
# As pair-revive (passed 2026-12-23), the revive started as the game's
# own Revive choice (prompts press, as prompts-revive) once Rook has walked
# up: no teleport on screen (revive hold puts the reviver beside the body).
place=${PLACE:-test-field}
showcase_session
# Nova mortal again (showcase_session's god mode keeps it from going down:
# "revive down" set its health to 0 and nothing followed, 2026-12-23).
cmd god off
cmd revive fresh
expect 'revive fresh: no recent revive' 5
pcmd revive fresh
at "$place"
# Rook 11 m ahead and off to the side, turned half away: it sprints in on
# the navmesh's curve once Nova is down (never a statue waiting).
pat "$(offset "$place" 11 4 "$(awk -v y="$(spot "$place" | awk '{ print $4 }')" 'BEGIN { print y + 140 }')")"
pause 3 # settle: Rook's puppet at its spot on our game
mark
pmark
rec_start ours partner # (the sixth cut: both views of the same moment, synced by their sound)
pause 1
cmd revive down
expect 'revive: our V is down \(revivable\)' 10
expect_partner 'revive: [^ ]+ is down' 10
pause 1 # the downed view: "You are down", the world on its side, Rook already coming
# Rook walks to 1 m from where Nova lies, facing it, and takes the game's
# Revive choice on Nova's body.
query body position
read -r bx by bz _ <<<"$body"
stand=$(offset "$place" 1.0 0.5)
pwalk "$(echo "$stand" | awk -v y="$(yaw_to "$stand" "$bx $by $bz")" '{ print $1, $2, $3, y }')" sprint
pcmd prompts press
expect_partner 'prompts: revive pressed on [^ ]+: the game.s choice event' 5
expect_partner 'revive: our V kneels at the revive' 5
expect 'revive: our V is up at 40 %' 20
# Up: Rook steps back and looks round for more trouble, Nova's view comes
# round to it with a hand's ease (no one standing still).
rook_after=$(
  pilot_file rook-after <<P
limit 8
stick left -0.3 -0.45 0.6
stick left 0 0
$(ease right 0.5 0.05 0.9)
wait 0.4
$(ease right -0.6 -0.05 1.0)
wait 0.5
P
)
nova_after=$(
  pilot_file nova-after <<P
limit 8
wait 0.6
$(ease right 0.35 0.08 1.1)
wait 0.5
stick left 0 0.3 0.6
stick left 0 0
wait 0.4
P
)
pilot_bg partner "$rook_after"
rook_p=$!
pilot_bg ours "$nova_after"
nova_p=$!
wait "$rook_p" || true
wait "$nova_p" || true
rec_stop
