# As a guest: the host's cursor on its choice hub is marked on the same option of ours (a chip and its name in its colour), and follows it; the marks go with the hub
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-22 (sweep)
ensure join
peer host --mode front --body male --story tools/scenarios/dialogue-marks.story
expect 'in the session as player' 30
expect 'choice: hub shown \(2 options\)' 20
expect_peer 'story step: hub 501 ' 5
# patterns: the marks' key is "hub N: NAME on I" (Dialogue.reds), a value with a colon, which the collector takes for none
expect 'choice: marks on hub 7700501: tandem-peer on 1' 10
shot dialogue-mark-host
# patterns: the marks' key is "hub N: NAME on I" (Dialogue.reds), a value with a colon, which the collector takes for none
expect 'choice: marks on hub 7700501: tandem-peer on 0' 10
expect 'choice: hub closed' 15
expect 'choice: marks cleared' 5
# (No watchdog reject: the game's start loads for 6 s before this scenario's first line; a stall during it fails the expects.)
