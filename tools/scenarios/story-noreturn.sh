# As a guest: the host passing a point of no return is told once in the warning line
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance c)
ensure join
peer host --mode mirror --body male --story tools/scenarios/story-noreturn.story
expect 'in the session as player' 30
expect 'story: the host passed a point of no return: the ending follows, its credits send us home' 20
shot story-noreturn
reject 'watchdog: game thread silent'
