# As a guest of a replayed host whose NPC fires at it every 3 s: our game fires the shot from the NPC's proxy and decides the hit
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-06 (passes.txt, instance a)
ensure join
host_world recordings/npcs.rec --mode idle --body female --shoot-you 3
expect 'in the session as player' 30
# Our V's health as the game holds it, before the shots (and the lowest it
# goes from here: regeneration fills a 5 % hit within seconds).
query before health
expect_value "$before" '>' 0
# In the shooter's line of fire. The mock arms the replayed NPC nearest our
# V: from the test field, one of the three gangers 6 m ahead on open ground
# (-915..-911 1885.5 36.2). From the landing at -912.86 1868.53 38.36 (where
# the first armed NPC sat, 2026-11-22) the nearest was that trio 17 m off
# and below, and the landing's edge stopped every round 12-16 m from the
# muzzle (b32, §13.200): a miss as vanilla's.
at test-field
expect 'npcs: guest, own crowd off' 20
expect 'puppet 6[0-9]{4}: controller handed to the engine' 30
expect_peer 'npc [0-9]+ fires at player [0-9]+' 15
# The proxy is handed the NPC's weapon, then fires it at our V.
# (A shot before its proxy exists, in the replay's first seconds, is lost:
# no NPC here yet to fire it.)
expect 'shots: npc [0-9]+.s shot at us fired from its proxy' 20
# Our game decides: a hit (reported to the host) or a miss by the target's
# own rules. Over a few shots at least one lands on a V standing still.
expect 'shots: npc [0-9]+.s shot hit our V \(our game.s decision\)' 20
# ...and told to everyone as the hit it was (the puppet reacts to it).
expect 'hit taken: our V.s first, by npc [0-9]+, told to the others' 5
expect_peer 'player [0-9]+ took a hit: by npc [0-9]+' 5
# The landed shot took health off our V (not only a line saying so).
query after health low
expect_changed "$before" "$after" down
# Only what comes after: the previous host's goodbye may be just past the start.
mark
pkill -x tandem-peer
expect 'session ended' 60
reject 'watchdog: game thread silent'
