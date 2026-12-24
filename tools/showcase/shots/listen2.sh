# Shot 4, retaken (3 s kept): Nova walks up to Viktor at his clinic, his talk starts by itself, she picks "How's biz?", Viktor answers; Rook stands aside where both are seen, hears it and reads the same subtitles; both screens recorded
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
# No "story scene play" (the coordinator, 21:5x): listen 26's talk had started
# by itself at vik-garage and the command started it again, nine options on
# both screens. Here the game starts it as Nova comes near.
allow_fallback "listen hub"
allow_fallback "v lipsync"
allow_fallback "workspot not entered"
SHOWCASE_SKIP=0 # indoors: the hour does not show
still_dir=${HP_STILLS:-}
pick=${LISTEN_PICK:-5} # the hub's fifth row, "How's biz?" (listen 26: a shop row, appearance, the mural, Johnny, biz)
showcase_session
# Rook first, behind and right of the stool, looking left of Viktor (1.5 m
# past the stool): Viktor right of the hub's list on Rook's screen, Nova's
# profile in front of him.
stand=$(offset vik-stool -2.2 1.4)
look=$(offset vik-stool 1.5 -1.0)
pat "$(echo "$stand" | awk -v y="$(yaw_to "$stand" "$look")" '{ print $1, $2, $3, y }')"
at vik-garage
stool=$(spot vik-stool)
read -r sx sy sz _ <<<"$stool"
if [ -n "$still_dir" ]; then
  shotpair listen-still
  cp "$out"/listen-still*.png "$still_dir"/ 2>/dev/null || true
  rm -f "$still_dir/listen.go" "$still_dir/listen.stop"
  for _i in $(seq 1 36); do
    [ -f "$still_dir/listen.go" ] && break
    [ -f "$still_dir/listen.stop" ] && fail "the still refused the framing"
    sleep 5
  done
fi
walk_up=$(
  pilot_file nova-talk <<P
limit 60
walk $sx $sy within 0.8 pace walk timeout 15
until choices > 0 timeout 20
wait 2
choose $pick
wait 8
P
)
rec_start ours partner
mark
pmark
pause 1
pilot_bg ours "$walk_up"
nova=$!
expect_partner 'listen: .+ chooses: their options are shown here \(the host.s hub\)' 30
wait "$nova" || note "nova's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-nova-talk.log" | tail -2 | tr '\n' ' ')"
rec_stop
note "viktor's lines: $(since | grep -cE 'listen: our line said for the players near'), partner's subtitles: $(psince | grep -cE 'subtitle shown')"
note "hub rows on the partner: $(psince | grep -E 'chooses: their options' | tail -1 | cut -c30-200)"
at vik-garage
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
