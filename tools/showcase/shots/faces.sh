# Shot todo-faces (the sixth cut, 3 s kept, split): a woman's V and a man's, their own faces in good light; Rook walks slowly in on hers, then turns to his; recorded on both games
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# No instance has a save with a woman's V: she is the mock player, a third
# V in the session (--body female; the look partner-woman and partner-face
# prove: seed 21 for no hat and no glasses, the creator's corpo face),
# named Mika (invented). She stands --ahead in front of Nova's V, facing it,
# and moves as Nova's V does: its own poses sent back, FACES_DELAY ms late
# so that the two do not breathe as one (a puppet with no poses stands
# idle, a hand on its hip: never in the picture). Nova stays still (she
# keeps her place in front of Nova); Rook, a real game's V, comes in from
# the side: the push in on her face, then a slow turn to Nova's (the
# man's). Nova's screen: her face full on, Rook walking in.
# Spoils it: a stand-in body, a hat or glasses over a face, a passer-by
# between them, her hand on her hip.
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
export SHOWCASE_HOUR=${SHOWCASE_HOUR:-15}
export SHOWCASE_WEATHER=${SHOWCASE_WEATHER:-24h_weather_sunny}
showcase_session
place=${PLACE:-kabuki-east-road}
ahead=${FACES_AHEAD:-1.8}
her=${FACES_NAME:-Mika}
at "${place//_/ }"
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
mark
pmark
peer join "$address" --mode front --ahead "$ahead" --delay "${FACES_DELAY:-1200}" --body female --voice female \
  --look random --seed 21 --shape creator --name "$her"
expect "$her joined \\(player [0-9]+" 20
expect 'player [0-9]+: their look \([1-9][0-9]* keys scheduled' 30
expect 'look: entity [0-9a-f]+ dressed \([1-9][0-9]* keys\)' 20
# (No clothes-watch check here: it watches the first puppet, Rook, and
# runs only after "test query clothes dress"; her face is judged on the
# take's frames.)
expect_partner 'look: entity [0-9a-f]+ dressed \([1-9][0-9]* keys\)' 30
# Rook beside the two, FACES_SIDE m off their line, facing it, turned to
# her face.
yaw=$(spot "$place" | awk '{ print $4 }')
half=$(awk -v a="$ahead" 'BEGIN { print a / 2 }')
pat "$(offset "$place" "$half" "${FACES_SIDE:-4}" "$(awk -v y="$yaw" 'BEGIN { print y + 90 }')")"
await_pvalue pworld = running 20 world
pause 3 # settle: each puppet drawn and dressed on both games
aim_at_partner partner "$her"
pause 1
# Rook: slowly in (her face grows), held, then a slow turn left to Nova.
rook_in=$(
  pilot_file rook-in <<P
limit 15
wait 1.5
stick left 0 ${FACES_STICK:-0.3} ${FACES_WALK_SECS:-2.5}
stick left 0 0
wait 1.5
stick right ${FACES_PAN:--0.25} 0 ${FACES_PAN_SECS:-1.2}
stick right 0 0
wait 2.5
P
)
rec_start ours partner
pilot_bg partner "$rook_in"
rook_p=$!
wait "$rook_p" || note "rook's steps: $(tail -2 "$out/pilot-partner-rook-in.log" | tr '\n' ' ')"
rec_stop
reject 'spawning .*Character\.TandemStandIn'
reject_partner 'spawning .*Character\.TandemStandIn'
mark
pkill -x tandem-peer || true
expect 'marker: player [0-9]+ removed' 45
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
