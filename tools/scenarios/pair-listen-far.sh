# Two games, listening in (scene-replay.md §14) has a reach: our V (the host) talks to a vendor with the partner far off (160 m): nothing of it reaches the partner (no scene, no line, no subtitle, no body); the partner walks within 10 m and hears the rest; screenshot pairs
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# needs two games
# SCENE, ENTRY, HAND as pair-listen-host. The host passes a conversation
# to the games within 40 m of it (50 m to leave: listen::Audience).
# A minor conversation that holds V (tier 4 events; dialoguesQuests: Minor,
# listened in): a vendor's bark scene (drink_generic_store) has no tier
# event, so our V was never in it and nothing was listened in (2026-12-01).
scene=${SCENE:-base\\quest\\tertiary_characters\\default_dialogues\\victor_vector_default.scene}
entry=${ENTRY-victor_vector_default_start}
allow_fallback "listen hub"
allow_fallback "v lipsync"
allow_fallback "workspot not entered"
ensure host scene_test=on
# Viktor's default dialogue casts Viktor from his clinic's spawn set.
# SCENE_AT (a fixture or "X Y Z [YAW]") is where our V stands, by default
# at his stool facing him (vik-stool, 1.3 m): his talk choices reach all
# round; Misty's at her counter, meditating for mq033, is out of reach
# (research story.md §13.243). Our game starts his dialogue itself as our
# V comes within 8 m; the scene's start is played again (pair-listen-host).
scene_at=${SCENE_AT:-vik-stool}
PARTNER_KEYS=scene_test=on
# The partner far off before our V goes there: Viktor's clinic is a tier-2
# place (our restrictions for the guests, a moment), and a partner
# that shared it there, then went off, was taken back to watch it
# (spectating's reach, b32). Far: the h10 fixture, 160 m off (FAR_AT).
partner_join
pat "${FAR_AT:-h10}"
pause 2 # settle: our game has the partner's V far off before the scene picks its audience; no line shows it
# Our log from our V's arrival on: its dialogue takes it as it comes, and
# is listened in then (2026-12-06 15:55: 0.9 s before the teleport settled),
# before at re-marks the log past the loading screen on the way from far.
mark
pmark
arrived_file=$mark_file arrived_line=$mark_line
at "$scene_at"
# Its resource loaded first: the classifier reads it (scene_info).
scene_info "$scene"
[ -z "${HAND:-}" ] || cmd story scene play hand "$HAND"
cmd story scene play cast on
# shellcheck disable=SC2086 # (no entry: none passed)
cmd story scene play "$scene" $entry
expect 'scene play: (playing|refused)' 15
# (Viktor's own talk begins as our V comes within 8 m: refused as "it plays
# already" is that same scene, playing.)
since | has -E 'scene play: (playing|refused: it plays already)' || fail "the scene did not start: $(since | grep -E 'scene play: refused' | tail -1 | sed 's/.*scene play: //')"
# Listen-in is for a conversation that holds V (tier 2 and up,
# listen::ShareOf): one that gives V no part fails here, saying so.
pause 3 # settle: the scene casts its actors and takes V (no line says when)
cmd story scene play state
expect 'scene play: state: ' 5
since | grep -F 'scene play: state: ' | tail -1 | has -F 'our V in a scene' ||
  fail "the scene gives V no part ($(since | grep -F 'scene play: state: ' | tail -1 | sed 's/.*state: //' | cut -c1-200)): listen-in needs one that holds V (SCENE, ENTRY, HAND)"
# Its play began as our V arrived; the start played again is the same play.
expect_from "$arrived_file" "$arrived_line" 'listen: our conversation 0x[0-9a-f]+ plays for the players near' 15
# A line of Viktor's own: his dialogue waits for our V to take its talk
# choice; taken with the game's choice key, as a player does (up to two
# picks).
npc_line='listen: our line said for the players near \(npc [1-9][0-9]*,'
if ! await "$npc_line" 5 >/dev/null; then
  for pick in 1 2; do
    cmd test choice
    expect 'test choice: ' 5
    $game key 33 >/dev/null || true
    ! await "$npc_line" 15 >/dev/null || break
    note "pick $pick: no line of Viktor's yet"
  done
fi
since | has -E "$npc_line" || fail "no line of Viktor's said for the players near: $(since | grep -E 'listen: (a line|our line|our pick)|test choice: ' | tail -4 | sed 's/.*\] //' | tr '\n' '|' | cut -c1-300)"
pause 3 # settle: nothing of our conversation may reach the partner in this window (the checks below)
# Beyond reach: nothing of it on the partner's game.
pcmd story listen
expect_partner 'listen: our play 0 \(off, 0 actor\(s\)\); hearing 0 conversation\(s\), 0 line\(s\) spoken' 5
pcmd test query subtitles
expect_partner 'test query: subtitles = ' 5
psince | grep -F 'test query: subtitles = ' | tail -1 | has 'stand-in' && fail "the partner, far off, shows a line of our conversation"
reject_partner 'listen: .+.s conversation'
reject_partner 'listen: npc [0-9]+ follows'
shotpair pair-listen-far-1
# Within 10 m (5 m behind our V, in the clinic, facing the stool as our V
# does): it hears the scene from here on.
pmark
pat "$(spot "$scene_at" | awk '{ r = $4 * 3.14159265 / 180; print $1 + 5 * sin(r), $2 - 5 * cos(r), $3, $4 }')"
expect_partner 'listen: .+.s conversation [0-9]+ begins \(play [0-9]+, .* s in\): we listen in' 15
pause 3 # settle: the screenshots show the partner facing the scene
shotpair pair-listen-far-2
note "partner: $(psince | grep -E 'listen: ' | tail -4 | sed 's/.*listen: //' | tr '\n' '|' | cut -c1-240)"
cmd story scene play stop
cmd story scene play cast off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
