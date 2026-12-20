# As a guest: joining a host whose story is past its point of no return tells it once, in words (quest-carryover.md stage A2, story-coop.md plan 7); our own story mark read before the host's journal replaces it
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure join
peer host --mode mirror --body male --story tools/scenarios/story-join-notes.story
expect 'in the session as player' 30
expect 'story: our own story mark: ' 20
expect_peer 'story step: progress 40 ending ep1' 10
expect 'story: join note 2 ' 15
shot story-join-notes
reject 'watchdog: game thread silent'
