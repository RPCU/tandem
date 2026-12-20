# As a guest of a replayed host: a dialog line the engine started on one of the host's NPCs (NpcVoice kVoiceLine) queued on our proxy of it, once, and counted in the presence report
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance c)
ensure join
# The line: q105's first line (V's, as a stand-in: a string id the game has),
# said by a ganger's proxy; its subtitle is the game's own chatter widget's.
peer host --mode idle --body male --replay recordings/npcs.rec --voice-npcs 3 --voice-line 1498223335105585152
expect 'in the session as player' 30
expect 'puppet 6[0-9]{4}: controller handed to the engine' 30
expect_peer 'npc [0-9]+ says dialog line 1498223335105585152' 20
expect 'voice: proxy [0-9]+ says the owner.s line 1498223335105585152 \(the first dialog line heard\)' 10
# The same line again within 30 s: heard already, not said twice.
expect_peer 'npc [0-9]+ says dialog line 1498223335105585152' 10
expect 'voice: proxy [0-9]+.s line 1498223335105585152 heard already' 5
cmd presence report
expect 'dialog lines sent [0-9]+, said [1-9][0-9]*' 5
reject 'watchdog: game thread silent'
