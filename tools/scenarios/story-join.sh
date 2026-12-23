# As a guest 280 m from the host's cinematic: the prompt to join it, and taking it brings our V beside the host by the regroup action
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-22 (sweep)
ensure join
at kabuki-market
# The mock host on the test field, 280 m from our V: past the offer's 100 m,
# and on ground, as a real host stands (120 m north of our V, in mirror
# mode, was in the air: our V fell under the map beside it, `landing lost` 6 s
# after the checks, 02:14 2026-12-23).
read -r hx hy hz _ <<<"$(spot test-field)"
peer host --mode region --region-at "$hx,$hy,$hz" --region-far 0 --region-walk-at -1 --region-npcs 0 --body male --story tools/scenarios/story-join.story
expect 'in the session as player' 30
expect 'story: join offer shown' 20
shot story-join-offer
cmd story join
expect 'story: join offer accepted: on the way to tandem-peer' 5
expect_peer 'player [0-9]+ is on the way' 10
expect 'travel: arrived next to tandem-peer' 60
pause 8 # settle: a fall under the spot says so within a few seconds of the landing
reject 'landing: our V fell'
# Taken once: nothing left to accept.
cmd story join
expect 'story: no join offer to accept' 5
reject 'travel: still black'
reject 'watchdog: game thread silent'
