# Shots 5 and 6 (split screen): on a call, Nova picks "See through Rook's optics": Nova's screen is Rook's view of a ganger 40 m from Nova; Nova quickhacks it from there with its own deck (Overheat), the upload and the burning on both screens; both recorded at once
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
# A ganger standing 6 m ahead of the spot (ours: Nova's game runs it).
at "$place"
mark
cmd npc spawn 1
expect 'npc spawn: 1 gangers?' 10
pause 2 # settle: the ganger in the world (no line shows it)
ganger=$(offset "$place" 6 0)
# Rook 5 m from it, facing it; Nova 40 m back down the street, facing
# away: what Nova will see is Rook's view, not its own.
# (optics2) Rook on the street's line, 1 m behind the spot, the ganger
# 7 m ahead in the middle of its view (take 60: Rook landed 7 m off its
# spot and the ganger was out of its picture).
rook=$(offset "$place" "${OPTICS_ROOK_F:--1}" "${OPTICS_ROOK_S:-0}")
# (optics2) Nova away first, so that Rook lands on a free spot
# (opticsfix) a far spot proven by standing on it when OPTICS_FAR is set
optics_far=${OPTICS_FAR:--1088.18_1991.48_13.40_0}
at "${optics_far//_/ }"
pat "$(echo "$rook" | awk -v y="$(yaw_to "$rook" "$ganger")" '{ print $1, $2, $3, y }')"
pause 4 # settle: both landed, the ganger streamed on Rook's game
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
# (optics2) the take starts at the pick, not on the empty street
rec_start ours partner
pause 1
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
cmd optics turn 0 "${OPTICS_TURN_DOWN:--3}"
expect 'optics: gaze turned to yaw' 5
expect 'optics: the look-at follows the optics view' 15
pause 1 # Nova's screen: Rook's view, the ganger in it (the hack within 3 s)
# What Rook's view looks at, quickhacked with Nova's deck (the game's own
# upload: cost, bar, effect); Rook's game shows the upload on its copy.
cmd optics hack "$hack"
expect "optics hack: $hack on [0-9]+, [0-9.]+ m from our V" 5
expect_partner "hacks: player 1 uploads $hack on npc [0-9]+ \\(.* shown on its proxy\\)" 10
pause 7 # the upload's bar, then the effect, on both screens
cmd optics off
expect 'optics: our own eyes again' 5
pause 2
rec_stop
cmd npc spawn clear
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
