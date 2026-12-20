# As a guest: the host's timed hub shows the game's own timer bar, run as far as the host's (story-coop.md plan 2), and closes with it; no `choice widget` fallback
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance c)
ensure join
peer host --mode front --body male --story tools/scenarios/story-probe-moment-timed.story
expect 'in the session as player' 30
expect 'choice: hub shown \(2 options\)' 20
expect_peer 'story step: timedhub 502 ' 5
expect 'choice: hub 7700502 drawn by the game.s choice widget' 10
shot timed-hub-timer
expect 'choice: hub closed' 15
