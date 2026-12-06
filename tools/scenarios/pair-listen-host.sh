# Two games, listening in (scene-replay.md §14), the other way: our V (the host) talks to a vendor (Misty), the partner (a guest) 2.5 m behind hears the vendor's and our V's lines from their bodies, sees each subtitle once and the vendor in our scene's pose; nothing of it touches the partner's story; screenshot pairs
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# SCENE, ENTRY, HAND as pair-listen-vendor (here on our game). The host's
# own subtitles of the conversation go as its lines, not as the story's
# (Dialogue.reds: no "subtitle: sent" for them).
# A minor conversation that holds V (tier 4 events; dialoguesQuests: Minor,
# listened in): a vendor's bark scene (drink_generic_store) has no tier
# event, so our V was never in it and nothing was listened in (2026-12-01).
scene=${SCENE:-base\\quest\\tertiary_characters\\default_dialogues\\misty_default.scene}
entry=${ENTRY-live_in}
allow_fallback "listen hub"
allow_fallback "v lipsync"
allow_fallback "workspot not entered"
ensure host scene_test=on
# Misty's default dialogue casts Misty from her shop's spawn set: at the
# test field she is not there (her actor gone, no tier event, V never held:
# b30). SCENE_AT (a fixture or "X Y Z [YAW]") is where our V stands, by
# default at her counter facing her (misty-counter): live_in offers its talk
# choice only within 2.8 m of her, facing her (research story.md §13.216);
# from Viktor's clinic, 31 m off, she never spoke and was no actor
# (2026-12-05). The partner stands 2.5 m behind our V (BEHIND), out of
# that reach.
scene_at=${SCENE_AT:-misty-counter}
PARTNER_KEYS=scene_test=on
at "$scene_at"
partner_join
pat "$(spot "$scene_at" | awk -v d="${BEHIND:-2.5}" '{ r = $4 * 3.14159265 / 180; print $1 + d * sin(r), $2 - d * cos(r), $3, $4 }')"
pcmd prompts face
expect_partner "prompts face: our V [0-9.]+ m from player [0-9]+'s puppet, facing it" 12
mark
pmark
# Its resource loaded first: the classifier reads it (scene_info).
scene_info "$scene"
[ -z "${HAND:-}" ] || cmd story scene play hand "$HAND"
cmd story scene play cast on
# Our conversation's lines from its start on: Misty's own bark before it
# (an overhead line as our V stands at her counter, no scene holding V) is
# the story's, sent as such (2026-12-06 02:46, 2.4 s before the play).
mark
# shellcheck disable=SC2086 # (no entry: none passed)
cmd story scene play "$scene" $entry
expect 'scene play: (playing|refused)' 15
since | has -E 'scene play: playing' || fail "the scene did not start: $(since | grep -E 'scene play: refused' | tail -1 | sed 's/.*scene play: //')"
# Listen-in is for a conversation that holds V (tier 2 and up,
# listen::ShareOf): one that gives V no part fails here, saying so.
pause 3 # settle: the scene casts its actors and takes V (no line says when)
cmd story scene play state
expect 'scene play: state: ' 5
since | grep -F 'scene play: state: ' | tail -1 | has -F 'our V in a scene' ||
  fail "the scene gives V no part ($(since | grep -F 'scene play: state: ' | tail -1 | sed 's/.*state: //' | cut -c1-200)): listen-in needs one that holds V (SCENE, ENTRY, HAND)"
expect 'scenes: 0x[0-9a-f]+ is listened in \(minor\)' 15
# Its play heard by the players near (Listen.reds, one line a play): the
# story's "our conversation (tier N) is heard" comes once a run of minor
# scenes, and Viktor's clinic dialogue, listened in as V walks in, already
# said it (2026-12-05 21:32).
expect 'listen: our conversation is heard by the players near \(play [0-9]+\)' 15
expect 'listen: our conversation 0x[0-9a-f]+ plays for the players near \(play [0-9]+, [0-9]+ actor\(s\)\)' 10
# The partner hears it, and is not held by it (not the story's scene).
expect_partner 'listen: .+.s conversation [0-9]+ begins \(play [0-9]+, .* s in\): we listen in' 10
expect_partner 'listen: npc [0-9]+ acts in .+.s conversation' 10
expect_partner 'listen: npc [0-9]+ follows .+.s conversation' 10
# A line of Misty's own: live_in waits for our V to take its talk choice;
# taken with the game's choice key, as a player does (up to two picks).
npc_line='listen: our line said for the players near \(npc [1-9][0-9]*,'
if ! await "$npc_line" 5 >/dev/null; then
  for pick in 1 2; do
    cmd test choice
    expect 'test choice: ' 5
    $game key 33 >/dev/null || true
    ! await "$npc_line" 15 >/dev/null || break
    note "pick $pick: no line of Misty's yet"
  done
fi
since | has -E "$npc_line" || fail "no line of Misty's said for the players near: $(since | grep -E 'listen: (a line|our line|our pick)|test choice: ' | tail -4 | sed 's/.*\] //' | tr '\n' '|' | cut -c1-300)"
expect_partner 'listen: .+.s line [0-9]+ \(npc [1-9][0-9]*.*\): voiced, subtitle shown' 10
pcmd test query subtitles
expect_partner 'test query: subtitles = [0-9]+ (own|stand-in) [0-9]+ ' 5
pause 1 # settle: the screenshots show the line's subtitle
shotpair pair-listen-host-1
note "partner's board: $(psince | grep -F 'test query: subtitles = ' | tail -1 | sed 's/.*subtitles = //' | cut -c1-200)"
pcmd story listen
expect_partner 'listen: our play 0 \(off, 0 actor\(s\)\); hearing 1 conversation\(s\)' 5
note "partner: $(psince | grep -E 'listen: our play ' | tail -1 | sed 's/.*listen: //' | cut -c1-200)"
pause 3 # settle: the screenshots show the vendor in our scene's pose
shotpair pair-listen-host-2
# Our conversation's lines are not the story's: no subtitle sent as such,
# no story scene staged, no hold on the partner.
reject 'subtitle: sent \(type (1|4|8|9)\)'
reject 'scene: our scene plays for the guests'
reject_partner 'story: weapons lowered'
reject_partner 'scene: the host.s scene begins'
# The partner goes far off (FAR_AT, the h10 fixture by default, 160 m):
# over there, though it goes on here.
pmark
pat "${FAR_AT:-h10}"
expect_partner 'listen: .+.s conversation is over here' 15
cmd story scene play stop
cmd story scene play cast off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
