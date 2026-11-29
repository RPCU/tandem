# Two games, listening in (scene-replay.md §14) stops at romance: our V (the host) in Judy's romance scene, the partner 4 m off hears and sees nothing of it, our V busy to it; a vendor scene tandem.ini lists private stays private too; screenshot pairs
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# ROMANCE (a side quest's scene with a romance partner alone; the
# classifier's private_actors) and LISTED (a minor scene, listed in our
# private_scenes) pick the two scenes. Both are started by story scene play
# (scene_test on both).
romance=${ROMANCE:-base\\quest\\side_quests\\sq030\\scenes\\sq030_10_sex.scene}
listed=${LISTED:-base\\open_world\\scenes\\generic_vendors\\drink_generic_store.scene}
allow_fallback "workspot not entered"
ensure host scene_test=on "private_scenes=$listed"
PARTNER_KEYS=scene_test=on
partner_join
pat "$(spot test-field | awk '{ print $1 + 4, $2, $3, $4 }')"
pcmd prompts face
expect_partner "prompts face: our V [0-9.]+ m from player [0-9]+'s puppet, facing it" 12
# ---- a romance ----
mark
pmark
cmd story scene play "$romance"
expect 'scene play: (playing|refused)' 15
since | grep -qE 'scene play: playing' || fail "the romance scene did not start: $(since | grep -E 'scene play: refused' | tail -1 | sed 's/.*scene play: //')"
expect 'scenes: 0x[0-9a-f]+ is private \(romance\)' 15
expect 'story: private scene \(romance, tier [0-9]+\): the others see us busy' 15
expect_partner 'story: .+ is busy \(private scene\)' 15
pause 3 # settle: the screenshots show our V busy, nothing of the scene on the partner's
shotpair pair-listen-romance-1
reject 'listen: our conversation'
reject_partner 'listen: .+.s conversation'
pcmd test query subtitles
expect_partner 'test query: subtitles = ' 5
psince | grep -F 'test query: subtitles = ' | tail -1 | grep -q 'stand-in' && fail "the partner shows a line of our romance"
cmd story scene play stop
expect 'story: private scene over' 16
# ---- a scene tandem.ini lists private ----
mark
pmark
cmd story scene play "$listed"
expect 'scene play: (playing|refused)' 15
since | grep -qE 'scene play: playing' || fail "the listed scene did not start: $(since | grep -E 'scene play: refused' | tail -1 | sed 's/.*scene play: //')"
expect 'story: private scene \(listed private, tier [0-9]+\): the others see us busy' 15
pause 3 # settle: the screenshots show our V busy, nothing of the scene on the partner's
shotpair pair-listen-romance-2
reject 'listen: our conversation'
reject_partner 'listen: .+.s conversation'
cmd story scene play stop
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
