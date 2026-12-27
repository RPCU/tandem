# A partner's ground slam, chain lightning and cyberware explosion play on its puppet here (the game's own attack effects from its body), and hurt nobody here
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# combat-coverage.md, "Berserk, ground slam, superhero landing" and
# "Cyberware abilities": Cue Slam, ChainLightning, CyberwareExplosion (v56),
# played from the puppet (AbilityCues.reds), whose hits are dropped
# (Outcomes.reds IsRemoteComputed). The mock guest stands 3 m beside V and
# uses one every 4 s, in turn.
# To look at: the slam's ground wave round the puppet, an arc from 2 m ahead
# of it to two points beyond, the explosion's flash and shockwave on it.
ensure host
query before health
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode mirror --offset 3,0,0 --body male \
  --abilities 4
expect 'joined \(player [0-9]+' 20
expect 'controller handed to the engine' 20
await_puppet
# The turn that began as it joined is not looked at: its slam came 0.04 s after
# the join, before the puppet had a body, and was drawn nowhere (2026-12-27).
expect_peer 'ability: cyberware explosion' 20
mark
expect_peer 'ability: ground slam' 20
expect "abilities: player [0-9]+'s ground slam played on its puppet \\(reach 1(\\.0+)?, both waves\\)" 5
shot presence-abilities-slam
expect_peer 'ability: chain lightning \(2 links\)' 10
expect "abilities: player [0-9]+'s chain lightning drawn from its strike to " 5
shot presence-abilities-chain
expect_peer 'ability: cyberware explosion' 10
expect "abilities: player [0-9]+'s cyberware explosion played on its puppet \\([0-9]+ so far; its blast true\\)" 5
shot presence-abilities-explosion
reject 'chain lightning link with no start just before'
reject 'outcomes: [0-9]+ struck by player'
# Nothing of it hit our V.
query after health
expect_changed "$before" "$after" same
reject 'watchdog: game thread silent'
