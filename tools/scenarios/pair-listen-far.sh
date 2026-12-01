# Two games, listening in (scene-replay.md §14) has a reach: our V (the host) talks to a vendor with the partner 80 m off: nothing of it reaches the partner (no scene, no line, no subtitle, no body); the partner walks within 10 m and hears the rest; screenshot pairs
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# SCENE, ENTRY, HAND as pair-listen-host. The host passes a conversation
# to the games within 40 m of it (50 m to leave: listen::Audience).
# A minor conversation that holds V (tier 4 events; dialoguesQuests: Minor,
# listened in): a vendor's bark scene (drink_generic_store) has no tier
# event, so our V was never in it and nothing was listened in (2026-12-01).
scene=${SCENE:-base\\quest\\tertiary_characters\\default_dialogues\\misty_default.scene}
entry=${ENTRY-live_in}
allow_fallback "listen hub"
allow_fallback "listen face"
allow_fallback "v lipsync"
allow_fallback "workspot not entered"
ensure host scene_test=on
PARTNER_KEYS=scene_test=on
partner_join
pat "$(spot test-field | awk '{ print $1 + 80, $2, $3, $4 }')"
pause 2 # settle: our game has the partner's V 80 m off before the scene picks its audience; no line shows it
mark
pmark
[ -z "${HAND:-}" ] || cmd story scene play hand "$HAND"
cmd story scene play cast on
# shellcheck disable=SC2086 # (no entry: none passed)
cmd story scene play "$scene" $entry
expect 'scene play: (playing|refused)' 15
since | grep -qE 'scene play: playing' || fail "the scene did not start: $(since | grep -E 'scene play: refused' | tail -1 | sed 's/.*scene play: //')"
# Listen-in is for a conversation that holds V (tier 2 and up,
# listen::ShareOf): one that gives V no part fails here, saying so.
pause 3 # settle: the scene casts its actors and takes V (no line says when)
cmd story scene play state
expect 'scene play: state: ' 5
since | grep -F 'scene play: state: ' | tail -1 | grep -qF 'our V in a scene' ||
  fail "the scene gives V no part ($(since | grep -F 'scene play: state: ' | tail -1 | sed 's/.*state: //' | cut -c1-200)): listen-in needs one that holds V (SCENE, ENTRY, HAND)"
expect 'listen: our conversation 0x[0-9a-f]+ plays for the players near' 15
expect 'listen: our line said for the players near' 30
pause 3 # settle: nothing of our conversation may reach the partner in this window (the checks below)
# Beyond reach: nothing of it on the partner's game.
pcmd story listen
expect_partner 'listen: our play 0 \(off, 0 actor\(s\)\); hearing 0 conversation\(s\), 0 line\(s\) spoken' 5
pcmd test query subtitles
expect_partner 'test query: subtitles = ' 5
psince | grep -F 'test query: subtitles = ' | tail -1 | grep -q 'stand-in' && fail "the partner, 80 m off, shows a line of our conversation"
reject_partner 'listen: .+.s conversation'
reject_partner 'listen: npc [0-9]+ follows'
shotpair pair-listen-far-1
# Within 10 m: it hears the scene from here on.
pmark
pat "$(spot test-field | awk '{ print $1 + 8, $2, $3, $4 }')"
expect_partner 'listen: .+.s conversation [0-9]+ begins \(play [0-9]+, .* s in\): we listen in' 15
pcmd prompts face
pause 3 # settle: the screenshots show the partner facing the scene
shotpair pair-listen-far-2
note "partner: $(psince | grep -E 'listen: ' | tail -4 | sed 's/.*listen: //' | tr '\n' '|' | cut -c1-240)"
cmd story scene play stop
cmd story scene play cast off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
