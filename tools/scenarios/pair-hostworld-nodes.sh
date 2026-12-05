# Two games: the partner joins our world and takes our story's world nodes and prefab variants (a quest's barricades and set dressing): every one it can switch is switched, out of its V's reach and through its quest freeze, and neither game crashes; home again by its own save
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# docs/architecture/story.md, "The host's world", item 5; engine facts
# §13.193 (questWorldStateSystem's maps, read behind the layout check). Best
# with a partner save at another point of the story than ours: the more of
# their story nodes differ, the more are switched. Unattended: read from
# both logs.
PARTNER_KEYS="host_world=on"
ensure host host_world=on
# Our world's state is read as on 2.50 (the feature `world nodes` on).
cmd story world nodes
expect 'world: world state: [0-9]+ world nodes set by quests, [0-9]+ prefabs with [0-9]+ variants set' 10
reject 'world state: unavailable'
partner_join
# (Our keys were resolved, and our world's nodes said, once our session
# began: at the hosting, before the mark (b32). The joiner gets them from
# the session's record: its lines below.)
expect_partner 'home: in the host.s world; our V.s record begins' 20
expect_partner 'host world: [1-9][0-9]* of the catalogue.s [0-9]+ story world nodes and prefabs name a node in our world' 30
expect_partner 'host world: the host.s world nodes and variants here: [0-9]+ switched' 40
# A pass over the catalogue takes about 5 s, each switch 0.1 s at most.
pause 40
pcmd story world nodes
# patterns: the line begins with the native's own report (worldstate.cpp's std::format, read
# by HostWorld.reds' line), which the collector does not follow across
expect_partner 'world: world state: [0-9]+ world nodes set by quests.*the host.s word usable true; [0-9]+ switched, [0-9]+ differ from the host.s now \([0-9]+ near us, [0-9]+ not in our world: switchable left 0\)' 10
shotpair pair-hostworld-nodes
# Near the partner's V a node waits until it is farther; one its own story
# set and ours never did stays its own (the fallback, its registry's).
# Home: the partner leaves, its own save loads, its own world nodes again.
pmark
pcmd coop leave
expect_partner 'home: our V.s record written; loading our own save' 20
expect_partner 'home: our V.s co-op gains are given and saved' 120
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
