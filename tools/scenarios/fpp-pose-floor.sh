# As a guest: the host's V lying on the floor of q101_07c, a workspot with anim sets for the base rigs too: read as authored for the puppet, played on its own graph, never hidden
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-28 (#171)
ensure join
# Its final anim sets: man_base, woman_base, player_{ma,wa}_skeleton
# (research engine/story.md §13.183).
peer host --mode front --body male --activity workspot --activity-workspot 'base\workspots\quest\main_quests\part1\q101\07c_johnny_triggers\q101_07c__player_lying_on_ground.workspot' --activity-at 4 --activity-for 16
# Until puppets have a workspot component of their own (the seated pose for
# scene workspots, another branch), the puppet that may play it cannot.
allow_fallback 'workspot not entered'
expect 'in the session as player' 30
expect 'poses: player [0-9]+.s workspot 2989155388837911441: authored for this body' 20
expect 'poses: player [0-9]+: plays its workspot' 5
pause 4 # settle: the screenshot shows the puppet lying in its workspot's pose
# To look at: the host's puppet lies on the floor 3 m ahead, as the host's
# V does (once the puppet can play workspots).
shot fpp-pose-floor
reject 'poses: player [0-9]+: hidden'
expect 'poses: player [0-9]+: its own body' 25
reject 'degraded: fallback pose data unread'
reject 'watchdog: game thread silent'
