# As a guest: the host's world on ours (its gates' facts, Dogtown and the Watson lockdown as the host's), and on leaving our own save loaded, every fact as before the join
# shellcheck shell=bash disable=SC2317,SC2154
# docs/architecture/story.md, "The host's world"; progression.md, "The trip
# home". The mock host says the opposite of our own world for three gates'
# facts; the overlay sets them, our own open world reacts; the host goes:
# our own save loads (the game's loading screen) and each fact reads as it
# did before the join. A test game never saves (saves = off): the trip home's
# save is counted as written. Unattended: every check is read from the log.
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
shot hostworld-leave-in
# The host goes: home by our own save, never a save of the host's world.
mark
pkill -x tandem-peer
expect 'session ended' 60
expect 'home: our V.s record written; loading our own save' 20
expect 'save: home: loading our own save' 10
expect 'home: a co-op record of our V waits on disk' 120
expect 'home: our V.s gains given' 60
expect 'home: our V.s co-op gains are given and saved' 60
world_fact back_lock watson_prolog_lock
world_fact back_dogtown ep1_side_content
world_fact back_act2 q101_done
expect_value "$back_lock" = "$lock"
expect_value "$back_dogtown" = "$dogtown"
expect_value "$back_act2" = "$act2"
shot hostworld-leave-home
reject 'save: back from co-op: saved'
reject 'watchdog: game thread silent'
