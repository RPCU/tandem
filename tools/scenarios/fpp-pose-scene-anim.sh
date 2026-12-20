# As a guest: a scene's animation plays on the host's V outside a workspot (a tier-3 scene's, q105's dollhouse): the puppet idles on its own graph, then its own body again
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance c)
# fpp-poses.md: every scene animation of the player is first person only
# (research engine/story.md §13.183); the host's game says one plays on its
# V (PlayerState's kMoveSceneAnim, protocol 55) and the puppet idles, as in
# a tier-4 conversation, never posed by the first-person animation.
ensure join
peer host --mode front --body female --scene-anim 8-20
expect 'in the session as player' 30
expect 'poses: player [0-9]+: idles on its own graph, a scene.s animation plays on its V' 20
pause 3 # settle: the screenshot shows the puppet standing idle, not posed
# To look at: the host's puppet stands idle 3 m ahead, never in a T-pose or
# a first-person pose.
shot fpp-pose-scene-anim
reject 'poses: player [0-9]+: hidden'
expect 'poses: player [0-9]+: its own body' 20
reject 'degraded: fallback pose data unread'
reject 'watchdog: game thread silent'
