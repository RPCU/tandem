# Shot todo-faces (the sixth cut, 3 s kept, split): a woman's V and a man's face to face in good light, each seeing the other's own face and clothes; both step slowly in (the push in), then Rook turns its head away and back; recorded on both games
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# Two real games, no mock: what each screen shows is the other V as its own
# game built it (the face and body shape chosen at its creation and its
# clothes go with the look, players.md; partner-woman and partner-face prove
# it against the mock). Needs one instance's save with a woman's V and the
# other's with a man's: refused at once when both are the same (each game
# says its own V's voice in "our look sent", the body's). The light: by day
# in the sun (SHOWCASE_HOUR, SHOWCASE_WEATHER, PLACE). Spoils it: a stand-in
# body or face, a hat or glasses over the face, a passer-by between them.
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
export SHOWCASE_HOUR=${SHOWCASE_HOUR:-15}
export SHOWCASE_WEATHER=${SHOWCASE_WEATHER:-24h_weather_sunny}
showcase_session
# sex_of GAMEDIR: female or male, the V that game last sent as its own.
sex_of() {
  remote "cd '$1'; f=\$(ls -t red4ext/logs/tandem-*.log | head -1); grep -a 'our look sent:' \"\$f\" | tail -1" |
    grep -oE 'voice (male|female)' | cut -d' ' -f2
}
nova=$(sex_of "$dir")
rook=$(sex_of "$pdir")
note "Nova's V: ${nova:-?}, Rook's V: ${rook:-?}"
[ -n "$nova" ] && [ -n "$rook" ] || fail "faces: a game sent no look of its V"
[ "$nova" != "$rook" ] || fail "faces: both Vs are ${nova}: one instance needs a save with a woman's V, the other a man's"
place=${PLACE:-kabuki-east-road}
at "${place//_/ }"
# Rook 4.5 m ahead, facing Nova; both turned to the other's face.
pat "$(offset "$place" 4.5 0 "$(awk -v y="$(spot "$place" | awk '{ print $4 }')" 'BEGIN { print y + 180 }')")"
await_pvalue pworld = running 20 world
pause 3 # settle: each puppet drawn, dressed, on the other's game
aim_at_partner ours
aim_at_partner partner
pause 1
# The push in: both step slowly in to some 2 m apart; then Rook looks
# aside (its head and body turn on Nova's screen) and back at Nova.
nova_in=$(
  pilot_file nova-in <<P
limit 15
wait 1
stick left 0 ${FACES_STICK:-0.3} ${FACES_NOVA_SECS:-3}
stick left 0 0
wait 4
P
)
rook_in=$(
  pilot_file rook-in <<P
limit 15
wait 1
stick left 0 ${FACES_STICK:-0.3} ${FACES_ROOK_SECS:-2}
stick left 0 0
wait 1.5
stick right 0.45 0 0.9
stick right 0 0
wait 1.2
stick right -0.45 0 0.9
stick right 0 0
wait 2
P
)
rec_start ours partner
pause 1 # lead-in: face to face, still
pilot_bg ours "$nova_in"
nova_p=$!
pilot_bg partner "$rook_in"
rook_p=$!
wait "$nova_p" || note "nova's steps: $(tail -2 "$out/pilot-nova-in.log" | tr '\n' ' ')"
wait "$rook_p" || note "rook's steps: $(tail -2 "$out/pilot-partner-rook-in.log" | tr '\n' ' ')"
pause 1
rec_stop
reject 'spawning .*Character\.TandemStandIn'
reject_partner 'spawning .*Character\.TandemStandIn'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
