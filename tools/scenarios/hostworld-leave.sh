# As a guest: the host's world on ours (its gates' facts, Dogtown and the Watson lockdown as the host's), and on leaving our own save loaded, every fact as before the join, the session's items as it left them
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c)
# docs/architecture/story.md, "The host's world"; progression.md, "The trip
# home". The mock host says the opposite of our own world for three gates'
# facts; the overlay sets them, our own open world reacts; the host goes:
# our own save loads (the game's loading screen) and each fact reads as it
# did before the join. A test game never saves (saves = off): the trip home's
# save is counted as written. In the session our V upgrades a weapon it
# owned before, gets a handgun upgraded twice with a scope installed and
# equipped in its second weapon slot, learns a crafting spec, earns
# XP (up to three of level, street cred and the skills, those not at their
# top), eddies, a perk and an attribute
# (VRecordTest.reds): back home each reads as the session left it (the
# record's items, exactly). Unattended: every check is read from the log.
ensure join host_world=on
# An entry of our story whose people stand near us waits until they stream out.
allow_fallback "host entry"
mark
world_fact lock watson_prolog_lock
world_fact dogtown ep1_side_content
world_fact act2 q101_done
# The host's world: each the other way round from ours.
flip() { if [ "${1:-0}" = 0 ]; then echo 1; else echo 0; fi; }
wlock=$(flip "$lock")
wdogtown=$(flip "$dogtown")
wact2=$(flip "$act2")
peer host --mode front --body male --host-world "watson_prolog_lock=$wlock,ep1_side_content=$wdogtown,q101_done=$wact2"
expect 'in the session as player' 30
expect 'home: in the host.s world; our V.s record begins' 20
expect 'host world: the host.s world applies here now' 20
pause 3
world_fact now_lock watson_prolog_lock
world_fact now_dogtown ep1_side_content
world_fact now_act2 q101_done
expect_value "$now_lock" = "$wlock"
expect_value "$now_dogtown" = "$wdogtown"
expect_value "$now_act2" = "$wact2"
# The session's gains: XP, a perk, an attribute, eddies, an upgrade, a modded and equipped new gun, a spec.
# The kinds our V can still gain XP in (the test save's V may be at the
# level cap).
query kinds vitem kinds
expect_value "$kinds" '~' '^[A-Za-z]+( [A-Za-z]+){0,2}$'
# shellcheck disable=SC2086 # (kinds: words)
query xp_before vitem xp $kinds
query dev_before vitem dev
query money_before money
# shellcheck disable=SC2086 # (kinds: words)
query earned vitem earn 20000 $kinds
query bought vitem buy
expect_value "$bought" '~' '^[0-9]+$'
query cash vitem cash 777
query change vitem change
expect_value "$change" '~' '^[0-9]+ [0-9]+ [0-9]+ [0-9]+ [0-9]+$'
read -r old_num old_seed new_num new_seed spec_num <<<"$change"
expect 'test vitem: (the scope|a part) installed' 5
# The requests handled, then the record's 5 s snapshot and its items' state.
pause 8
query old_in vitem state "$old_num" "$old_seed"
query new_in vitem state "$new_num" "$new_seed"
query spec_in vitem spec "$spec_num"
# shellcheck disable=SC2086 # (kinds: words)
query xp_in vitem xp $kinds
query dev_in vitem dev
query money_in money
read -r -a xps_before <<<"$xp_before"
read -r -a xps_in <<<"$xp_in"
for i in "${!xps_before[@]}"; do expect_changed "${xps_before[$i]}" "${xps_in[$i]:-}" up; done
expect_changed "$money_before" "$money_in" +777
expect_value "$dev_in" != "$dev_before"
expect_value "$new_in" '~' 'upgraded 2(\.0+)? .* parts [^ ]+=[^ ]+ .*slot [0-9]+:1$'
expect_value "$old_in" '~' 'upgraded [1-9]'
expect_value "$spec_in" = known
shot hostworld-leave-in
# The host goes: home by our own save, never a save of the host's world.
mark
pkill -x tandem-peer
expect 'session ended' 60
expect 'home: our V.s record written; loading our own save' 20
expect 'save: home: loading our own save' 10
expect 'home: a co-op record of our V waits on disk' 120
expect 'home: our V.s gains given' 60
expect 'home: our V.s gains and items are as the session left them' 30
expect 'home: our V.s co-op gains are given and saved' 60
query old_back vitem state "$old_num" "$old_seed"
query new_back vitem state "$new_num" "$new_seed"
query spec_back vitem spec "$spec_num"
# shellcheck disable=SC2086 # (kinds: words)
query xp_back vitem xp $kinds
query dev_back vitem dev
query money_back money
expect_value "$xp_back" = "$xp_in"
expect_value "$dev_back" = "$dev_in"
expect_value "$money_back" = "$money_in"
expect_value "$old_back" = "$old_in"
expect_value "$new_back" = "$new_in"
expect_value "$spec_back" = known
world_fact back_lock watson_prolog_lock
world_fact back_dogtown ep1_side_content
world_fact back_act2 q101_done
expect_value "$back_lock" = "$lock"
expect_value "$back_dogtown" = "$dogtown"
expect_value "$back_act2" = "$act2"
shot hostworld-leave-home
reject 'save: back from co-op: saved'
reject 'watchdog: game thread silent'
# Our V as our save has it again for the next scenario: a test game never
# saves, so the gains given at home live only in memory, and the next join
# would take them as our V's baseline (held at the next trip home).
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60 # (till here it ends in a loading screen: a crash in it would pass)
