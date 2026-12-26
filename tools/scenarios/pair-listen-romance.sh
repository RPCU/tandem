# Two games, listening in (scene-replay.md §14) stops at romance: our V (the host) alone with a romance partner in a one-to-one scene, the partner 4 m off hears and sees nothing of it, our V busy to it; a scene tandem.ini lists private stays private too; screenshot pairs
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# needs two games
# ROMANCE (a scene whose only actors are a romance partner, as the
# classifier reads them: tandem.ini private_actors) and LISTED (a minor
# scene, listed in our private_scenes) pick the two scenes, ROMANCE_ENTRY
# and LISTED_ENTRY their entry points. Both are started by story scene play
# (scene_test on both) at SCENE_AT (Viktor's clinic).
# A real romance partner's scene (Judy's sq030, b29-b32) never holds our V
# at the test field: its partner is not there. Misty is, by Viktor's
# clinic (pair-listen-host), and her own dialogue's actors are Misty and
# her holocall's (dialoguesQuests, 2 actors, the 2.50 archives): with
# private_actors = misty she is the romance partner here, the classifier's
# path for Judy, Panam or River alone with V. LISTED: Viktor's own
# dialogue, next door (dialoguesQuests, 2 actors).
romance=${ROMANCE:-base\\quest\\tertiary_characters\\default_dialogues\\misty_default.scene}
romance_entry=${ROMANCE_ENTRY-live_in}
listed=${LISTED:-base\\quest\\tertiary_characters\\default_dialogues\\victor_vector_default.scene}
listed_entry=${LISTED_ENTRY-victor_vector_default_start}
allow_fallback "workspot not entered"
allow_fallback "v lipsync"
ensure host scene_test=on private_actors=misty "private_scenes=$listed"
scene_at=${SCENE_AT:-vik-clinic}
PARTNER_KEYS=scene_test=on
# The clinic's own dialogue (Viktor's, LISTED) holds our V at tier 2 as it
# arrives: private (listed) from then on, before the romance plays
# (2026-12-05: the romance line never came, our V private already). The
# partner joins first, so its "busy" from then is in its log after pmark.
partner_join
pmark
at "$scene_at"
pat "$(spot "$scene_at" | awk '{ print $1 + 4, $2, $3, $4 }')"
pcmd prompts face
expect_partner "prompts face: our V [0-9.]+ m from player [0-9]+'s puppet, facing it" 12
# ---- a romance ----
mark
# Its resource loaded first: the classifier reads it (scene_info).
scene_info "$romance"
cmd story scene play cast on
# shellcheck disable=SC2086 # (no entry: none passed)
cmd story scene play "$romance" $romance_entry
expect 'scene play: (playing|refused)' 15
since | has -E 'scene play: playing' || fail "the romance scene did not start: $(since | grep -E 'scene play: refused' | tail -1 | sed 's/.*scene play: //')"
expect 'scenes: 0x[0-9a-f]+ is private \(romance\)' 15
expect 'story: private scene \(romance, tier [0-9]+\): the others see us busy' 15
expect_partner 'story: .+ is busy \(private scene\)' 15
pause 3 # settle: the screenshots show our V busy, nothing of the scene on the partner's
shotpair pair-listen-romance-1
reject 'listen: our conversation'
reject_partner 'listen: .+.s conversation'
pcmd test query subtitles
expect_partner 'test query: subtitles = ' 5
psince | grep -F 'test query: subtitles = ' | tail -1 | has 'stand-in' && fail "the partner shows a line of our romance"
cmd story scene play stop
# The clinic holds our V at tier 2 by itself (our restrictions for the
# guests there): a private scene lasts until our V is let go, so it is over
# once our V is out of it. (Read from before the teleport: at marks the log
# past its loading screen.)
log_file=$(remote "cd '$dir'; ls -t red4ext/logs/tandem-*.log | head -1")
log_from=$(remote "wc -l < '$dir/$log_file'")
at test-field
over=''
for _ in $(seq 1 16); do
  if remote "tail -n +$((log_from + 1)) '$dir/$log_file' | grep -aq 'story: private scene over'"; then
    over=1
    break
  fi
  pause 1 # settle: the private scene's end, read once a second (16 s at most)
done
[ -n "$over" ] || fail "no 'story: private scene over' within 16 s of our V leaving the clinic"
# ---- a scene tandem.ini lists private ----
# Back at the clinic, its dialogue (listed) takes our V as it arrives,
# maybe before at returns: read from before the teleport, as above.
log_file=$(remote "cd '$dir'; ls -t red4ext/logs/tandem-*.log | head -1")
log_from=$(remote "wc -l < '$dir/$log_file'")
at "$scene_at"
mark
pmark
scene_info "$listed"
# shellcheck disable=SC2086 # (no entry: none passed)
cmd story scene play "$listed" $listed_entry
expect 'scene play: (playing|refused)' 15
# (Viktor's own talk begins as our V comes within 8 m: refused as "it plays
# already" is that same scene, playing.)
since | has -E 'scene play: (playing|refused: it plays already)' || fail "the listed scene did not start: $(since | grep -E 'scene play: refused' | tail -1 | sed 's/.*scene play: //')"
listed_said=''
for _ in $(seq 1 15); do
  if remote "tail -n +$((log_from + 1)) '$dir/$log_file' | grep -aqE 'story: private scene \(listed private, tier [0-9]+\): the others see us busy'"; then
    listed_said=1
    break
  fi
  pause 1 # settle: the listed scene's private line, read once a second (15 s at most)
done
[ -n "$listed_said" ] || fail "no 'story: private scene (listed private, tier N): the others see us busy' within 15 s"
pause 3 # settle: the screenshots show our V busy, nothing of the scene on the partner's
shotpair pair-listen-romance-2
reject 'listen: our conversation'
reject_partner 'listen: .+.s conversation'
cmd story scene play stop
cmd story scene play cast off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
