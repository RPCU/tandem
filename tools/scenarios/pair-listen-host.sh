# Two games, listening in (scene-replay.md §14), the other way: our V (the host) talks to a vendor (Viktor), the partner (a guest) 1.8 m behind hears the vendor's and our V's lines from their bodies, sees each subtitle once and the vendor in our scene's pose; nothing of it touches the partner's story; screenshot pairs
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# SCENE, ENTRY, HAND as pair-listen-guest (here on our game). The host's
# own subtitles of the conversation go as its lines, not as the story's
# (Dialogue.reds: no "subtitle: sent" for them).
# A minor conversation that holds V (tier 4 events; dialoguesQuests: Minor,
# listened in): a vendor's bark scene (drink_generic_store) has no tier
# event, so our V was never in it and nothing was listened in (2026-12-01).
scene=${SCENE:-base\\quest\\tertiary_characters\\default_dialogues\\victor_vector_default.scene}
entry=${ENTRY-victor_vector_default_start}
# (No "listen hub": the partner, 1.8 m from our V, has our hub shown.)
allow_fallback "v lipsync"
allow_fallback "workspot not entered"
ensure host scene_test=on
# Viktor's default dialogue casts Viktor from his clinic's spawn set.
# SCENE_AT (a fixture or "X Y Z [YAW]") is where our V stands, by default
# at his stool facing him (vik-stool, 1.3 m): his talk choices reach all
# round (research story.md §13.243). Not Misty's at her counter: meditating
# for mq033 she has her back to it, 3.9 m off, and her talk choice is a
# 2.8 m pie on her front: our hub came up and went 0.26 s later
# (2026-12-06 02:46). Our game starts Viktor's dialogue itself for a V
# within 8 m of him: our V waits at START_AT (vik-garage, 9 m off) until
# the partner stands 2.5 m behind the stool (BEHIND; 1.8 until 2026-12-24: 2 m or more apart), facing it as our V
# does, then walks in; the scene's start is played again (as
# pair-listen-npc does).
scene_at=${SCENE_AT:-vik-stool}
PARTNER_KEYS=scene_test=on
# The class is said once a scene is first checked: at vik-garage (9 m) the
# game may already start Viktor's talk (16:10, 2026-12-06), so it is read
# from before our V comes there.
# The partner is in the session before that: a cold start of its game took
# 4 min, our V waiting at vik-garage meanwhile, Viktor talking to it since
# the first ones (play 1, no other said after; 21:55, 2026-12-22).
partner_join
mark
class_file=$mark_file class_line=$mark_line
pmark
heard_file=$pmark_file heard_line=$pmark_line
at "${START_AT:-vik-garage}"
pat "$(spot "$scene_at" | awk -v d="${BEHIND:-2.5}" '{ r = $4 * 3.14159265 / 180; print $1 + d * sin(r), $2 - d * cos(r), $3, $4 }')"
mark
pmark
# Its resource loaded first: the classifier reads it (scene_info).
scene_info "$scene"
[ -z "${HAND:-}" ] || cmd story scene play hand "$HAND"
cmd story scene play cast on
# Our conversation's lines from our V's arrival on (its dialogue may take
# it as it comes): an NPC's bark before it is the story's, sent as such
# (Misty's, 2026-12-06 02:46, 2.4 s before the play). Its first lines are
# read from here (expect_from) should a loading screen on the way re-mark
# the log (pair-listen-far, 2026-12-06 15:55).
mark
arrived_file=$mark_file arrived_line=$mark_line
at "$scene_at"
# shellcheck disable=SC2086 # (no entry: none passed)
cmd story scene play "$scene" $entry
expect 'scene play: (playing|refused)' 15
# Our game may have started Viktor's talk itself as our V came near: then
# it plays already, and that play is the one listened in (a second play's
# choices joined the first's in one hub: nine options for five on both
# screens, listen-26 2026-12-23).
since | has -E 'scene play: (playing|refused: it plays already)' || fail "the scene did not start: $(since | grep -E 'scene play: refused' | tail -1 | sed 's/.*scene play: //')"
# Listen-in is for a conversation that holds V (tier 2 and up,
# listen::ShareOf): one that gives V no part fails here, saying so.
pause 3 # settle: the scene casts its actors and takes V (no line says when)
cmd story scene play state
expect 'scene play: state: ' 5
since | grep -F 'scene play: state: ' | tail -1 | has -F 'our V in a scene' ||
  fail "the scene gives V no part ($(since | grep -F 'scene play: state: ' | tail -1 | sed 's/.*state: //' | cut -c1-200)): listen-in needs one that holds V (SCENE, ENTRY, HAND)"
# Its class, minor: the classifier's line, or the story's share it decides
# ("our conversation (tier N) is heard", said as our V comes into it from
# none). The classifier says a class it knows once a stay in scenes: our V
# taken by Viktor's talk at vik-garage after an earlier scenario's, its
# line was not said again (20:22, 2026-12-22).
expect_from "$class_file" "$class_line" 'scenes: 0x[0-9a-f]+ is listened in \(minor\)|story: our conversation \(tier [0-9]+\) is heard by the players near' 15
# Its play heard by the players near (Listen.reds, one line a play): the
# story's "our conversation (tier N) is heard" comes once a run of minor
# scenes, and Viktor's clinic dialogue, listened in as V walks in, already
# said it (2026-12-05 21:32). Read since our V came near him: his talk may
# take it at vik-garage, the same play going on at his stool.
expect_from "$class_file" "$class_line" 'listen: our conversation is heard by the players near \(play [0-9]+\)' 15
expect_from "$class_file" "$class_line" 'listen: our conversation 0x[0-9a-f]+ plays for the players near \(play [0-9]+, [0-9]+ actor\(s\)\)' 10
# The partner hears it, and is not held by it (not the story's scene).
expect_partner_from "$heard_file" "$heard_line" 'listen: .+.s conversation [0-9]+ begins \(play [0-9]+, .* s in\): we listen in' 10
expect_partner_from "$heard_file" "$heard_line" 'listen: npc [0-9]+ acts in .+.s conversation' 10
expect_partner_from "$heard_file" "$heard_line" 'listen: npc [0-9]+ follows .+.s conversation' 10
# Our hub on the partner's screen, its options once: the partner's own Viktor
# is not lent beside our talk with him (lent, its own talk choices stood
# beside our hub: nine options, four twice, the listen showcase 2026-12-23).
expect_partner_from "$heard_file" "$heard_line" 'listen: .+ chooses: their options are shown here \(the host.s hub\)' 20
# The options on each screen, as the choice boards hold them (F49, doubled
# options while listening in: its pass of 2026-12-23 counted none, its
# stills showed none): ours the game's hub with Viktor, the partner's our
# hub drawn there (Dialogue.reds ShowHub), the same count, none twice.
pause 1 # settle: the partner's board takes our hub on its tick
cmd test query choices
expect 'test query: choices = ' 5
pcmd test query choices
expect_partner 'test query: choices = ' 5
board=$(since | grep -F 'test query: choices = ' | tail -1 | sed 's/.*choices = //')
pboard=$(psince | grep -F 'test query: choices = ' | tail -1 | sed 's/.*choices = //')
ours=$(echo "$board" | sed -E 's/^([0-9]+) option.*/\1/')
theirs=$(echo "$pboard" | sed -E 's/^([0-9]+) option.*/\1/')
repeated=$(($(echo "$board" | sed -E 's/.*, ([0-9]+) repeated.*/\1/') + $(echo "$pboard" | sed -E 's/.*, ([0-9]+) repeated.*/\1/')))
note "options: ours $ours, the partner's $theirs, repeated $repeated (ours: $board; the partner's: $pboard)"
shotpair pair-listen-host-options
[ "$theirs" -gt 0 ] || fail "no option on the partner's screen (its board: $pboard)"
[ "$theirs" = "$ours" ] || fail "options: ours $ours, the partner's $theirs (ours: $board; the partner's: $pboard)"
[ "$repeated" = 0 ] || fail "an option stands twice on a screen (ours: $board; the partner's: $pboard)"
pmark
# The partner, 1.8 m from Viktor, has none of its own with him: near the
# host the character is the host's (story::RunsFrozen, pair-listen-vendor).
reject_partner "listen: our conversation (is heard by|.s hub up)"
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
expect_partner 'listen: .+.s line [0-9]+ \(npc [1-9][0-9]*.*\): voiced, subtitle shown' 10
pcmd test query subtitles
expect_partner 'test query: subtitles = [0-9]+ (own|stand-in) [0-9]+ ' 5
pause 1 # settle: the screenshots show the line's subtitle
shotpair pair-listen-host-1
note "partner's board: $(psince | grep -F 'test query: subtitles = ' | tail -1 | sed 's/.*subtitles = //' | cut -c1-200)"
reject_partner 'npcs: our own .* lent to our V near it'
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
# Each option once, on our hub (every hub we sent since our V arrived) and
# on the partner's (Dialogue.reds SayRepeat).
reject 'choice: .* repeats an option'
reject_partner 'choice: .* repeats an option'
# The partner goes far off (FAR_AT, the h10 fixture by default, 160 m):
# over there, though it goes on here.
pmark
pat "${FAR_AT:-h10}"
expect_partner 'listen: .+.s conversation is over here' 15
cmd story scene play stop
cmd story scene play cast off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
