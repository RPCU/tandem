# As a guest, our game loads a save inside the session: the session goes on, our own quests stay frozen and saving locked, the host's story is told again from our record and its restrictions come onto the V that plays now
# shellcheck shell=bash disable=SC2317
# research §13.349: every script system is new after a load and no player
# detach comes; before 2026-12-14 a guest's story stopped there and its
# quest freeze ended (read offline).
ensure join
peer host --mode front --body male --restrict GameplayRestriction.NoCombat --restrict-at 4 --restrict-for 120
expect 'in the session as player' 30
expect 'story: GameplayRestriction.NoCombat on, with the host.s moment' 20
mark
cmd test reload
expect 'test reload: loading our last save' 10
expect 'quest: a world loaded inside the session: own quests frozen still' 120
expect 'session: our world anew, the welcome told again \(player [0-9]+, 1 other\(s\), [1-9][0-9]* story message\(s\), [0-9]+ street vehicle\(s\) of the old world said gone\)' 10
expect 'story: joining the host.s story' 15
expect 'story: GameplayRestriction.NoCombat on, with the host.s moment' 20
reject 'quest: the world before left its quest freeze on'
reject 'session: starting as join'
reject 'watchdog: game thread silent'
