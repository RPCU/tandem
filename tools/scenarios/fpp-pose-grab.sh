# As a guest: the host's V in a boss's grab (the animals' boss and Sasquatch's ground and pound, its half of the pair), a workspot whose base-rig sets are empty: read as first person only, never played on the puppet; the host's game says the pair, so the puppet shows the pose stream, never hidden
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
ensure join
# melee.es' `grab` finisher pairs animal_boss_grab_enemy.workspot (the
# boss's half, man_massive) with animal_boss_grab_player.workspot (V's
# half: player_{man,woman}_skeleton.rig sets; man_base, man_big, man_fat,
# woman_base listed with no anim set): research combat.md §13.412. Its path
# hash 5844984721276190742 (0x511d8ea2cd40c016), as tools/archive/rdar.py
# hashes it.
peer host --mode front --body female --activity workspot --activity-workspot 'base\gameplay\workspots\takedowns\animal_boss_grab_player.workspot' --activity-paired yes --activity-at 4 --activity-for 16
expect 'in the session as player' 30
expect 'poses: player [0-9]+.s puppet animates rig [1-9][0-9]*' 20
# The empty base-rig sets are no animation for the puppet (until the fix
# they read as "authored for this body" and the puppet tried the workspot).
expect 'poses: player [0-9]+.s workspot 5844984721276190742: first person only' 20
expect 'poses: player [0-9]+: its own body, its half of a pair with an NPC \(the pose stream\)' 5
pause 2 # settle: the screenshot shows the puppet posed by its stream
# To look at: the host's puppet stands 3 m in front, shown (the mock's pose
# stream is its walk; in a real grab, V's body in the pair).
shot fpp-pose-grab
cmd poses report
expect 'poses: player [0-9]+: rig [1-9][0-9]*, workspot 5844984721276190742 \(first person only\)' 5
reject 'poses: player [0-9]+: hidden'
reject 'poses: player [0-9]+: plays its workspot'
# patterns: the label "activities: puppet N" reaches NpcAnims.reds' line through TandemSpot.Step, deeper than the collector follows
reject 'activities: puppet [0-9]+ (has no workspot component|could not take workspot)'
expect 'poses: player [0-9]+: its own body' 25
reject 'degraded: fallback pose data unread'
reject 'degraded: fallback workspot not entered'
reject 'watchdog: game thread silent'
