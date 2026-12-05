# Two games, listening in (scene-replay.md §14): the partner (a guest) talks to a vendor 4 m from our V (the host); our game hears the vendor's and the partner's V's lines from their bodies, shows each subtitle once on its own board, and draws the vendor in the partner's scene's pose; the partner's pick of its hub is read on ours as its V's line; screenshot pairs
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# SCENE (a minor .scene, vendorsOpenWorld or chatsOpenWorld) and ENTRY pick
# the conversation; it is started by the scene system's own entry on the
# partner (story scene play, §13.180; scene_test on both). HAND (an entity
# hash in decimal) gives the scene that NPC as its first actor found.
# Checked on both games' own state: the partner's classifier and stage, our
# subtitle board (`test query subtitles`: the line's id and text, ours or
# the game's own: the game's own under the real id means its voice played
# here), the pose stream's writes on our copy of the vendor.
# A minor conversation that holds V (tier 4 events; dialoguesQuests: Minor,
# listened in): a vendor's bark scene (drink_generic_store) has no tier
# event, so our V was never in it and nothing was listened in (2026-12-01).
scene=${SCENE:-base\\quest\\tertiary_characters\\default_dialogues\\misty_default.scene}
entry=${ENTRY-live_in}
# A listen-in scene's hub is its owner's to choose (we read it: an engine
# limit, the game's one choice widget); the V's mouth does not follow its
# line (an engine limit: fpp-poses.md, "V's face"); a workspot the scene puts the V
# in is a puppet's own fallback (activities.md).
allow_fallback "listen hub"
allow_fallback "v lipsync"
allow_fallback "workspot not entered"
ensure host scene_test=on
# Misty's default dialogue casts Misty from her shop's spawn set: at the
# test field she is not there (her actor gone, no tier event, V never held:
# b30). SCENE_AT (a fixture or "X Y Z") is where the Vs stand, by default
# Viktor's clinic, next to her shop.
scene_at=${SCENE_AT:-vik-clinic}
PARTNER_KEYS=scene_test=on
at "$scene_at"
partner_join
pat "$(spot "$scene_at" | awk '{ print $1 + 4, $2, $3, $4 }')"
pcmd prompts face
expect_partner "prompts face: our V [0-9.]+ m from player [0-9]+'s puppet, facing it" 12
mark
pmark
# Its resource loaded first: the classifier reads it (scene_info).
scene_info partner "$scene"
[ -z "${HAND:-}" ] || pcmd story scene play hand "$HAND"
pcmd story scene play cast on
# shellcheck disable=SC2086 # (no entry: none passed)
pcmd story scene play "$scene" $entry
expect_partner 'scene play: (playing|refused)' 15
psince | has -E 'scene play: playing' || fail "the partner's scene did not start: $(psince | grep -E 'scene play: refused' | tail -1 | sed 's/.*scene play: //')"
# Listen-in is for a conversation that holds V (tier 2 and up,
# listen::ShareOf): one that gives V no part fails here, saying so.
pause 3 # settle: the scene casts its actors and takes V (no line says when)
pcmd story scene play state
expect_partner 'scene play: state: ' 5
psince | grep -F 'scene play: state: ' | tail -1 | has -F 'our V in a scene' ||
  fail "the scene gives V no part ($(psince | grep -F 'scene play: state: ' | tail -1 | sed 's/.*state: //' | cut -c1-200)): listen-in needs one that holds V (SCENE, ENTRY, HAND)"
# The partner's game: a minor scene, heard by the players near.
expect_partner 'scenes: 0x[0-9a-f]+ is listened in \(minor\)' 15
# Its play heard by the players near (Listen.reds, one line a play): the
# story's "our conversation (tier N) is heard" comes once a run of minor
# scenes, and Viktor's clinic dialogue, listened in as V walks in, already
# said it (2026-12-05 21:32).
expect_partner 'listen: our conversation is heard by the players near \(play [0-9]+\)' 15
expect_partner 'listen: our conversation 0x[0-9a-f]+ plays for the players near \(play [0-9]+, [0-9]+ actor\(s\)\)' 10
# Ours: it begins here, its actor is ours to draw.
expect 'listen: .+.s conversation [0-9]+ begins \(play [0-9]+, .* s in\): we listen in' 10
expect 'listen: npc [0-9]+ acts in .+.s conversation' 10
expect 'listen: npc [0-9]+ follows .+.s conversation' 10
# A line: said on the partner's game, voiced and shown on ours.
# A line of it. Misty's live_in waits for V at her door (31 m from the
# clinic, and not an NPC our game shares there: npc 0, 2026-12-05), and
# Viktor's dialogue waits for V's choice: no line of the scene's own may
# come. Then one of the partner's V's, shown on its own subtitle board (story line),
# as a spoken pick is: the same path to the players near.
said=''
for _ in $(seq 1 15); do
  if psince | has 'listen: our line said for the players near'; then
    said=1
    break
  fi
  pause 1 # settle: a line of the scene's own, read once a second (15 s at most)
done
if [ -z "$said" ]; then
  note "no line of the scene's own in 15 s: the partner's V's (story line)"
  pcmd story line A listen-in test line
  expect_partner 'listen: our line said for the players near \(npc 0, player [0-9]+' 10
fi
expect 'listen: .+.s line [0-9]+ \(npc [0-9]+.*\): voiced, subtitle shown' 10
cmd test query subtitles
expect 'test query: subtitles = [0-9]+ (own|stand-in) [0-9]+ ' 5
pause 1 # settle: the screenshots show the line's subtitle
shotpair pair-listen-vendor-1
note "our board: $(since | grep -F 'test query: subtitles = ' | tail -1 | sed 's/.*subtitles = //' | cut -c1-200)"
# Once on screen: the game's own line (its voice played here) hides ours.
pause 3 # settle: the line's time on screen, the window the counts below are of
note "$(since | grep -cF 'subtitle: the game shows it itself: ours hidden') line(s) the game showed itself, $(since | grep -cF 'subtitle: shown (listening in)') shown by us"
# The vendor's body as the partner's scene poses it: the pose stream writes it.
cmd story listen
expect 'listen: our play 0 \(off, 0 actor\(s\)\); hearing 1 conversation\(s\)' 5
note "$(since | grep -E 'listen: our play ' | tail -1 | sed 's/.*listen: //' | cut -c1-200)"
pcmd story listen
expect_partner 'listen: our play [0-9]+ \(on, [0-9]+ actor\(s\)\)' 5
pause 3 # settle: the screenshots show the vendor in the partner's scene's pose
shotpair pair-listen-vendor-2
# The partner picks an option of its hub (its choice key, the game's own
# pick): we read it as its V's line, once. A silent option ([Leave], a
# skill check) is its text under its name; a spoken one its V's own line.
pmark
expect 'listen: .+ chooses: their options are theirs' 30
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
shotpair pair-listen-vendor-pick

# Nothing of it touches our story: no journal, hold or restriction of it.
reject 'story: weapons lowered'
reject 'story: private scene'
# We go far off (FAR_AT, the h10 fixture by default, 160 m): beyond reach,
# the conversation is over here though it goes on there.
mark
at "${FAR_AT:-h10}"
expect 'listen: .+.s conversation is over here' 15
pcmd story scene play stop
pcmd story scene play cast off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
