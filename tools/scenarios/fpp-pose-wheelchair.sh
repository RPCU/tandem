# As a guest: the host's V in q101's wheelchair, a workspot whose anim sets are the first-person body's only, read from the game's data: its puppet is hidden, never posed; up again, shown
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-28 (#171)
ensure join
# The workspot of q101_07c_johnny_triggers (research engine/story.md
# §13.183: its final anim sets are for player_{wa,ma}_skeleton.rig only).
peer host --mode front --body female --activity workspot --activity-workspot 'base\workspots\quest\main_quests\part1\q101\07b_johnny_triggers_misty\player__sit_wheelchair__sit_around__01.workspot' --activity-at 4 --activity-for 16
expect 'in the session as player' 30
expect 'poses: player [0-9]+.s puppet animates rig [1-9][0-9]*' 20
expect 'poses: player [0-9]+.s workspot 3264821666763472163: first person only' 20
expect 'poses: player [0-9]+: hidden, a first-person pose' 5
pause 2 # settle: the screenshot shows the puppet hidden in its first-person pose
# To look at: the host's puppet is not on screen (it was 3 m in front).
shot fpp-pose-wheelchair
cmd poses report
expect 'poses: player [0-9]+: rig [1-9][0-9]*, workspot 3264821666763472163 \(first person only\)' 5
# Never tried on the puppet: no workspot, no fallback for it.
# patterns: the label "activities: puppet N" reaches NpcAnims.reds' line through TandemSpot.Step, deeper than the collector follows
reject 'activities: puppet [0-9]+ (has no workspot component|could not take workspot)'
expect 'poses: player [0-9]+: its own body' 25
reject 'degraded: fallback pose data unread'
reject 'watchdog: game thread silent'
