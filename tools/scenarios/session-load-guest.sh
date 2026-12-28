# As a guest, our game loads a save inside the session: the session goes on, our own quests stay frozen and saving locked, the host's story is told again from our record and its restrictions come onto the V that plays now, and the host's bag lies in our new world
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance c)
# research §13.349: every script system is new after a load and no player
# detach comes; before 2026-12-14 a guest's story stopped there and its
# quest freeze ended (read offline); until pass 4 the session's bags were
# not shown to our new world.
ensure join handle_watch=on
peer host --mode front --body male --restrict GameplayRestriction.NoCombat --restrict-at 4 --restrict-for 120 --drop-item Items.FirstAidWhiffV0
expect 'in the session as player' 30
expect 'loot: world item [0-9]+ from player [0-9]+ lies at' 30
expect 'story: GameplayRestriction.NoCombat on, with the host.s moment' 20
mark
cmd test reload
expect 'test reload: loading our last save' 10
expect 'quest: a world loaded inside the session: own quests frozen still' 120
expect 'session: our world anew, the welcome told again \(player [0-9]+, 1 other\(s\), [1-9][0-9]* story message\(s\), [0-9]+ street vehicle\(s\) of the old world said gone\)' 10
expect 'story: joining the host.s story' 15
expect 'loot: world item [0-9]+ from player [0-9]+ lies at' 15
expect 'story: GameplayRestriction.NoCombat on, with the host.s moment' 20
# Our own bags of the world before (none here): the verdict on whose copy is
# real comes once the trip home has judged our V (progression.md).
expect 'home: our bags dropped before this load' 30
reject 'quest: the world before left its quest freeze on'
reject 'session: starting as join'
reject 'watchdog: game thread silent'
