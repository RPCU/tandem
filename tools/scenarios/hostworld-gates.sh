# Two games: the partner joins our world and is in it: its gates' facts (the Watson lockdown, Dogtown's gate, the acts) read ours, its story's community entries switched to ours; a screenshot of each screen; on leaving it is back in its own save
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# docs/architecture/story.md, "The host's world". Best with a partner save
# earlier in the story than ours (an early-story guest, a later host): the
# partner's own values (before the join) are then different from ours, and
# the overlay shows on both screens. Unattended: read from both logs.
PARTNER_KEYS="host_world=on"
ensure host host_world=on
world_fact lock watson_prolog_lock
world_fact dogtown ep1_side_content
world_fact gate q304_block_dogtown_gate
world_fact act2 q101_done
partner_join
expect 'host world: our world.s [0-9]+ facts set, [0-9]+ story entries active, said to the guests' 20
expect_partner 'home: in the host.s world; our V.s record begins' 20
expect_partner 'host world: the host.s world applies here now' 20
# Each pass of the catalogue takes about a second (facts) and seven (entries).
pause 10
world_fact plock watson_prolog_lock partner
world_fact pdogtown ep1_side_content partner
world_fact pgate q304_block_dogtown_gate partner
world_fact pact2 q101_done partner
expect_value "$plock" = "$lock"
expect_value "$pdogtown" = "$dogtown"
expect_value "$pgate" = "$gate"
expect_value "$pact2" = "$act2"
pcmd story world
expect_partner 'world: enabled true, heard true, usable true, overlay true' 10
shotpair hostworld-gates
# The gate notices are the fallback: with the host's world on, none.
reject_partner 'gates: at the Watson lockdown our story keeps'
reject_partner 'gates: at Dogtown.s gate our story keeps shut'
# Home: the partner leaves, its own save loads, its own facts again.
pmark
pcmd coop leave
expect_partner 'home: our V.s record written; loading our own save' 20
expect_partner 'home: our V.s co-op gains are given and saved' 120
pcmd story world before
expect_partner 'world: enabled true' 10
# Its own save's gates again: the ones that were ours already say nothing of
# the overlay above (both instances often play one save).
told=0
world_fact own_lock watson_prolog_lock partner
world_fact own_dogtown ep1_side_content partner
world_fact own_gate q304_block_dogtown_gate partner
world_fact own_act2 q101_done partner
[ "$own_lock" = "$lock" ] || told=$((told + 1))
[ "$own_dogtown" = "$dogtown" ] || told=$((told + 1))
[ "$own_gate" = "$gate" ] || told=$((told + 1))
[ "$own_act2" = "$act2" ] || told=$((told + 1))
note "$told of the 4 gates differ between the two saves: only those show the host's world applied (0: a partner save earlier in the story is needed)"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
