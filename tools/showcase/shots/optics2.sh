# Shots 5 and 6 (split screen): on a call, Nova picks "See through Rook's optics": Nova's screen is Rook's view, walking slowly, of an armed ganger 10 m ahead of it; Nova quickhacks it from there with its own deck (Overheat), the upload and the burning on both screens; both recorded at once
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# A two-game check as well as a take: each step expects what optics-look
# and optics-hack expect against the mock player (a step that fails
# between two real games is a bug, never staged).
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
SHOWCASE_PARTNER_KEYS=${SHOWCASE_PARTNER_KEYS:-link=ask}
place=${PLACE:-kabuki-east-road}
hack=${HACK:-QuickHack.OverheatLvl1Hack}
showcase_session
_op_trap=$(trap -p EXIT | sed "s/^trap -- '//; s/' EXIT\$//")
trap 'cmd npc hostile clear >/dev/null 2>&1; '"$_op_trap" EXIT
# (the coordinator, optics2 take 1: a passer-by in front of Rook took the
# hack and burned; the figure across the road untouched) An armed ganger
# OPTICS_RANGE (10) m ahead of the spot and 3 m to its right, hostile to
# Rook, holding its ground ("npc hostile puppets standing": it fights,
# it does not walk), so that Nova clearly sees who burns; Rook on the
# spot facing it, walking slowly towards it while Nova looks through its
# eyes. The hack's target is checked to be that ganger (its distance from
# Nova's V, the ganger's spawn spot known): a take whose hack hit anyone
# else fails.
at "$place"
mark
cmd npc hostile puppets standing "${OPTICS_RANGE:-10}"
expect 'npc hostile: .* spawning \(true\)' 10
ganger=$(since | grep -aoE 'npc hostile: in sight at \([-0-9.]+, [-0-9.]+, [-0-9.]+\)' | tail -1 | grep -oE '[-0-9.]+, [-0-9.]+, [-0-9.]+' | tr -d ,)
[ -n "$ganger" ] || ganger=$(offset "$place" "${OPTICS_RANGE:-10}" 3)
note "optics2: the ganger at $ganger"
pause 2 # settle: the ganger in the world, standing
rook=$(offset "$place" "${OPTICS_ROOK_F:-0}" "${OPTICS_ROOK_S:-0}")
# (optics2) Nova away first, so that Rook lands on a free spot
# (opticsfix) a far spot proven by standing on it when OPTICS_FAR is set
optics_far=${OPTICS_FAR:--1088.18_1991.48_13.40_0}
at "${optics_far//_/ }"
pat "$(echo "$rook" | awk -v y="$(yaw_to "$rook" "$ganger")" '{ print $1, $2, $3, y }')"
pause 4 # settle: both landed, the ganger streamed on Rook's game
query novapos position
# (take 3: "the look-at follows nothing", the ganger off the view's middle)
# Rook's eyes put on the ganger by the stick before the call.
rook_aim=$(
  pilot_file rook-optics-aim <<P
limit 8
act target proxy
face target tolerance 2 timeout 4
P
)
pgame pilot run "$rook_aim" >"$out/pilot-partner-rook-optics-aim.log" 2>&1 || note "rook's aim: $(tail -1 "$out/pilot-partner-rook-optics-aim.log")"
still_dir=${HP_STILLS:-}
if [ -n "$still_dir" ]; then
  shotpair optics-still
  cp "$out"/optics-still*.png "$still_dir"/ 2>/dev/null || true
  rm -f "$still_dir/optics.go" "$still_dir/optics.stop"
  for _i in $(seq 1 36); do
    [ -f "$still_dir/optics.go" ] && break
    [ -f "$still_dir/optics.stop" ] && fail "the still refused the framing"
    sleep 5
  done
fi
phone_call
# Rook's slow walk towards the ganger while Nova looks through its eyes,
# the ganger kept in the middle of its view by an eased stick.
rook_walk=$(
  pilot_file rook-optics-walk <<P
limit 20
act target proxy
stick left 0.04 0.12 0.4
stick left 0.02 0.26
repeat 10
  optional face target tolerance 3 timeout 0.6
  wait 0.3
end
stick left 0 0.1 0.4
stick left 0 0
P
)
# (optics2) the take starts at the pick, not on the empty street: Nova in
# the call's choices as the recording starts, the pick within a second
rec_start ours partner
pause 0.4
# On the call, Nova picks Rook's optics.
mark
pmark
cmd comms callpick "See through Rook's optics"
expect "holocall: See through Rook's optics chosen on the call with " 5
expect "optics: looking through Rook.s optics \(player [0-9]+\), our V held where it stands" 10
expect_partner 'optics: player 1 looks through our optics' 10
expect 'optics: watching through the partner.s camera \(fov [0-9.]+\)' 10
# (optics2, adcaf55) take 63: the crosshair 3 px above the ganger's hair;
# Nova's gaze 3 degrees down, onto his upper back
pilot_bg partner "$rook_walk"
walk_p=$!
cmd optics turn 0 "${OPTICS_TURN_DOWN:--3}"
expect 'optics: gaze turned to yaw' 5
expect 'optics: the look-at follows the optics view' 15
# The view ends with the call (take 2, OPTICS_HANGUP=1): the call kept,
# its choices on Rook's screen (the cut uses Nova's screen for the hack).
if [ "${OPTICS_HANGUP:-0}" = 1 ]; then
  pcmd comms hangup
  pause 1.5
  since | grep -aq 'optics: our own eyes again' && fail "the optics view ended with the call (retake with OPTICS_HANGUP=0)"
fi
pause 1 # Nova's screen: Rook's view, the ganger in it (the hack within 3 s)
# What Rook's view looks at, quickhacked with Nova's deck (the game's own
# upload: cost, bar, effect); Rook's game shows the upload on its copy.
cmd optics hack "$hack"
expect "optics hack: $hack on [0-9]+, [0-9.]+ m from our V" 5
hit=$(since | grep -aoE "optics hack: $hack on [0-9]+, [0-9.]+ m" | tail -1 | grep -oE '[0-9.]+ m$' | tr -d ' m')
want=$(awk -v a="$ganger" -v b="$novapos" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.1f", sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2) }')
note "optics2: the hack's target ${hit:-?} m from Nova's V, the ganger $want m"
awk -v h="${hit:-0}" -v w="$want" 'BEGIN { d = h - w; exit !(d < -2.5 || d > 2.5) }' && fail "the hack hit something ${hit} m from Nova's V, not the ganger ($want m): a passer-by in Rook's view"
expect_partner "hacks: player 1 uploads $hack on npc [0-9]+ \\(.* shown on its proxy\\)" 10
pause 7 # the upload's bar, then the effect, on both screens
cmd optics off
expect 'optics: our own eyes again' 5
pause 2
rec_stop
wait "$walk_p" || true
cmd npc hostile clear
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
