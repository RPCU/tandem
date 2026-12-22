# Two games, listening in (scene-replay.md §14) on a guest's conversation: the partner (a guest) plays a conversation with an NPC of its own world (Viktor's dialogue, which its own game starts at his stool, 9 m from our V, the host); our game hears the NPC's and the partner's V's lines from their bodies, shows each subtitle once on its own board, and draws the NPC in the partner's scene's pose; the partner's pick of its hub is read on ours as its V's line; screenshot pairs
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# SCENE (a minor .scene, vendorsOpenWorld or chatsOpenWorld) and ENTRY pick
# the conversation; one the partner's game does not start itself is started
# by the scene system's own entry there (story scene play, §13.180;
# scene_test on both). HAND (an entity hash in decimal) gives the scene that
# NPC as its first actor found.
# Checked on both games' own state: the partner's classifier and stage, our
# subtitle board (`test query subtitles`: the line's id and text, ours or
# the game's own: the game's own under the real id means its voice played
# here), the pose stream's writes on our copy of the vendor.
# A minor conversation that holds V (tier 4 events; dialoguesQuests: Minor,
# listened in): a vendor's bark scene (drink_generic_store) has no tier
# event, so our V was never in it and nothing was listened in (2026-12-01).
scene=${SCENE:-base\\quest\\tertiary_characters\\default_dialogues\\victor_vector_default.scene}
entry=${ENTRY-victor_vector_default_start}
# A listen-in scene's hub is its owner's to choose (we read it: an engine
# limit, the game's one choice widget); a V line whose clip cannot be played
# on its puppet (fpp-poses.md, "V's face"); a workspot the scene puts the V
# in is a puppet's own fallback (activities.md).
allow_fallback "listen hub"
allow_fallback "v lipsync"
allow_fallback "workspot not entered"
ensure host scene_test=on
# Viktor's default dialogue casts Viktor from his clinic's spawn set.
# SCENE_AT (a fixture or "X Y Z [YAW]") is where the partner's V stands, by
# default at his stool facing him (vik-stool, 1.3 m): his talk choices
# reach all round (research story.md §13.243). Not Misty's at her counter:
# meditating for mq033 she has her back to it, 3.9 m off, and her talk
# choice is a 2.8 m pie on her front: its hub came up and went 0.34 s later
# on the partner, as on the host in pair-listen-host (2026-12-06). Our V
# stands at HOST_AT (vik-garage, 9 m off, facing the stool), in earshot;
# our own game plays Viktor's dialogue there too (past the prologue it
# starts 200 ms into his 25 m subphase: research story.md §13.251). Viktor is
# ours to run (our region): the partner's scene plays its own copy, held
# back behind our Viktor's proxy, under our NPC's number (Npcs.reds
# NpcOfTwin). Its own copy is there because the side characters' phase
# (default_dialogs.questphase) runs on a frozen guest: it spawns Viktor as
# its V comes within 25 m (frozen with the story, it never did, and the
# partner's scene had no Viktor: 2026-12-06 16:03, 17:44, `0 actor(s)`;
# research story.md §13.245). Apart from our V (its world leads there), the
# partner's game starts his dialogue for its V itself, his quest options
# closed (§13.249; 2026-12-06 22:31, 0.4 s after its V reached the stool):
# that is the conversation heard. Played again by the scene system's entry
# it ran twice, one hub of both plays' options (9, each twice but one).
# Another SCENE, which nothing starts, is played by that entry (story scene
# play, §13.180) when no conversation of the partner's began within 8 s.
scene_at=${SCENE_AT:-vik-stool}
PARTNER_KEYS=scene_test=on
at "${HOST_AT:-vik-garage}"
partner_join
# From before the join: the partner's own Viktor talks to its V as it
# joins at his stool (its save's spot), classed then, and a scene that
# follows within 2 s is not classed again (scenes.cpp kNewStayUs,
# 2026-12-20).
join_file=$pmark_file join_line=$pmark_line
mark
pmark
pat "$scene_at"
played=''
if [ -n "${SCENE:-}" ] || ! pawait 'listen: our conversation is heard by the players near \(play [0-9]+\)' 8 >/dev/null; then
  # Its resource loaded first: the classifier reads it (scene_info).
  scene_info partner "$scene"
  [ -z "${HAND:-}" ] || pcmd story scene play hand "$HAND"
  pcmd story scene play cast on
  # shellcheck disable=SC2086 # (no entry: none passed)
  pcmd story scene play "$scene" $entry
  expect_partner 'scene play: (playing|refused)' 15
  psince | has -E 'scene play: playing' || fail "the partner's scene did not start: $(psince | grep -E 'scene play: refused' | tail -1 | sed 's/.*scene play: //')"
  played=1
fi
note "the partner's conversation: $([ -n "$played" ] && echo "by the scene system's entry" || echo "its own game's")"
# Listen-in is for a conversation that holds V (tier 2 and up,
# listen::ShareOf): one that gives V no part fails here, saying so.
pause 3 # settle: the scene casts its actors and takes V (no line says when)
pcmd story scene play state
expect_partner 'scene play: state: ' 5
psince | grep -F 'scene play: state: ' | tail -1 | has -F 'our V in a scene' ||
  fail "the scene gives V no part ($(psince | grep -F 'scene play: state: ' | tail -1 | sed 's/.*state: //' | cut -c1-200)): listen-in needs one that holds V (SCENE, ENTRY, HAND)"
# The partner's game: a minor scene, heard by the players near.
expect_partner_from "$join_file" "$join_line" 'scenes: 0x[0-9a-f]+ is listened in \(minor\)' 15
# Its play heard by the players near (Listen.reds, one line a play): the
# story's "our conversation (tier N) is heard" comes once a run of minor
# scenes, and Viktor's clinic dialogue, listened in as V walks in, already
# said it (2026-12-05 21:32).
expect_partner 'listen: our conversation is heard by the players near \(play [0-9]+\)' 15
expect_partner 'listen: our conversation 0x[0-9a-f]+ plays for the players near \(play [0-9]+, [0-9]+ actor\(s\)\)' 10
# Ours: it begins here, its actor is ours to draw.
expect 'listen: .+.s conversation [0-9]+ begins \(play [0-9]+, .* s in\): we listen in' 10
# Its NPC acts 15 s after the play began here (2026-12-06 22:31).
expect 'listen: npc [0-9]+ acts in .+.s conversation' 25
expect 'listen: npc [0-9]+ follows .+.s conversation' 10
# Its hub: Viktor's dialogue opens on it, no line of his before the
# partner's V takes an option (2026-12-06 21:52, 22:31). The partner picks
# with the game's choice key, as a player does: an option its game offers
# (a quest's is closed, never offered: `test choice` lists them, checked
# below). We read
# the pick as its V's line, once: a silent option ([Leave], a skill check)
# is its text under its name; a spoken one its V's own line. Picked at its
# first hub: the option the scenario once took to reach Viktor's line was
# the hub's only one for the next 40 s (the mural's small talk), and the
# pick read later waited for a hub that never came (22:32).
expect_partner "listen: our conversation's hub up" 15
expect 'listen: .+ chooses: their options are theirs' 15
pmark
pcmd test choice
expect_partner 'test choice: [1-9][0-9]* hub\(s\) up' 5
options=$(psince | grep -F 'test choice: ' | tail -1)
note "the partner's options${options#*hub(s) up, }"
# A guest holds Viktor's repeatable talk, never the story's (research
# story.md §13.252): Fool on the Hill's mural (mq033's scene, waiting at his
# clinic since the partner's save loaded: its running choice node's options
# left out) and the way into the chip's talk (q101's, closed by his table)
# are not offered; his small talk is (2026-12-06 22:31 offered all three).
! has -F 'saw a weird mural on the wall.' <<<"$options" || fail "Fool on the Hill's talk (mq033, a quest's scene) is offered to the partner"
! has -F "Let's talk Johnny and the chip." <<<"$options" || fail "the chip's talk (q101's) is offered to the partner"
has -F "How's biz?" <<<"$options" || fail "Viktor's small talk is not offered to the partner: ${options#*hub(s) up, }"
pgame key 33 >/dev/null || true
expect_partner 'listen: our pick [0-9]+ of hub -?[0-9]+ noted' 10
expect_partner 'listen: our pick (".*" said for the players near \(a silent option\)|was spoken: it goes as our V.s line)' 10
if psince | has -E 'listen: our pick ".*" said for the players near'; then
  picked=$(psince | grep -oE 'listen: our pick ".*" said' | tail -1 | sed -E 's/listen: our pick "(.*)" said/\1/')
  expect 'listen: .+ picked ".+" \(.* m\), subtitle shown' 10
  cmd test query subtitles
  expect 'test query: subtitles = .*stand-in 1 .+: ' 5
  since | grep -F 'test query: subtitles = ' | tail -1 | has -F "$picked" || fail "our board does not show the partner's pick \"$picked\""
  # Once: the pick is not voiced, nor shown a second time.
  [ "$(since | grep -cE 'listen: .+ picked ')" = 1 ] || fail "the partner's pick was shown more than once"
else
  expect 'listen: .+.s line [0-9]+ \(npc 0, their V, .* m\): voiced, subtitle shown' 10
  reject 'listen: .+ picked '
fi
pause 1 # settle: the screenshots show the pick's subtitle
shotpair pair-listen-guest-pick
# A line of Viktor's after the pick: said on the partner's game, voiced and
# shown on ours.
npc_line='listen: our line said for the players near \(npc [1-9][0-9]*,'
pawait "$npc_line" 20 >/dev/null || fail "no line of Viktor's said for the players near on the partner after its pick: $(psince | grep -E "listen: (a line|our line|our pick|our conversation's hub)|lent to our V" | tail -5 | sed 's/.*\] //' | tr '\n' '|' | cut -c1-400)"
expect 'listen: .+.s line [0-9]+ \(npc [1-9][0-9]*.*\): voiced, subtitle shown' 10
cmd test query subtitles
expect 'test query: subtitles = [0-9]+ (own|stand-in) [0-9]+ ' 5
pause 1 # settle: the screenshots show the line's subtitle
shotpair pair-listen-guest-1
note "our board: $(since | grep -F 'test query: subtitles = ' | tail -1 | sed 's/.*subtitles = //' | cut -c1-200)"
# Once on screen: the game's own line (its voice played here) hides ours.
pause 3 # settle: the line's time on screen, the window the counts below are of
note "$(since | grep -cF 'subtitle: the game shows it itself: ours hidden') line(s) the game showed itself, $(since | grep -cF 'subtitle: shown (listening in)') shown by us"
# The vendor's body as the partner's scene poses it: the pose stream writes it.
cmd story listen
# Hearing the partner's conversation. Our own play may be on: Viktor's
# dialogue starts for our V 200 ms into his subphase (25 m of his clinic)
# on any game past the prologue, not at 8 m (research story.md §13.251;
# 2026-12-06 21:52: `our play 2 (on, 1 actor(s))` at vik-garage, 9 m), and
# a V within the 12 m that draws his body is inside it.
expect 'listen: our play [0-9]+ \((on|off), [0-9]+ actor\(s\)\); hearing 1 conversation\(s\)' 5
note "$(since | grep -E 'listen: our play ' | tail -1 | sed 's/.*listen: //' | cut -c1-200)"
pcmd story listen
expect_partner 'listen: our play [0-9]+ \(on, [0-9]+ actor\(s\)\)' 5
pause 3 # settle: the screenshots show the vendor in the partner's scene's pose
shotpair pair-listen-guest-2

# Nothing of it touches our story: no journal, hold or restriction of it.
reject 'story: weapons lowered'
reject 'story: private scene'
# We go far off (FAR_AT, the h10 fixture by default, 160 m): beyond reach,
# the conversation is over here though it goes on there.
mark
at "${FAR_AT:-h10}"
expect 'listen: .+.s conversation is over here' 15
[ -z "$played" ] || pcmd story scene play stop
[ -z "$played" ] || pcmd story scene play cast off
# The partner's own talk with Viktor ends the game's way too: its V walks
# off. Left up, the next reset's pick opened his ripperdoc menu, and the
# partner stood paused through pair-listen-romance's join (2026-12-21).
pat "${FAR_AT:-h10}"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
