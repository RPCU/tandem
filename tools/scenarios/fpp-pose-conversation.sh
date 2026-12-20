# As a guest in the host's conversation (a vanilla scene at tier 4, its player's body sets read from the scene: none for the puppet's rig): our V stays ours, the host's puppet idles on its own graph, its line voiced on it; the hint lets us watch through the host's eyes (g) and back
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-28 (#171)
ensure join scene_replay=on
# The host V's line: a mock id, in no screenplay, so no clip (fpp-poses.md).
allow_fallback 'v lipsync'
# front: the host stands 3 m in front of our V, so we share its moment.
peer host --mode front --body female --story tools/scenarios/fpp-pose-conversation.story
expect 'in the session as player' 30
expect 'scene: the host.s scene begins' 20
expect 'poses: scene 14437112207150518066: [1-9][0-9]* body set\(s\) of its player, [1-9][0-9]* read: first person only' 30
expect 'poses: player [0-9]+: idles on its own graph' 10
expect 'spectate: watch offer shown \(the host.s eyes\)' 10
# Free: no forced watch, the puppet not hidden.
reject 'spectate: watching'
reject 'poses: player [0-9]+: hidden'
expect 'scene: line voiced \(npc 0, player [0-9]+' 10
pause 2 # settle: the screenshot shows the puppet in its own idle, the hint up
# To look at: the host's puppet standing 3 m ahead in its own idle (not
# posed, not on the floor, not hidden); our V moves; the hint "Watch
# through their eyes" with our binding.
shot fpp-pose-conversation-idle
# The player's choice (as if the key were pressed).
cmd story spectate choose
expect 'spectate: the player chooses to watch through the host.s eyes' 5
expect 'spectate: watching .*our V parked: \(g\) the player chose the host.s eyes' 10
pause 3 # settle: the screenshot shows the view through the host's eyes
shot fpp-pose-conversation-watched
cmd story spectate choose
expect 'spectate: the player stops watching' 5
expect 'spectate: watch offer shown \(the host.s eyes\)' 10
expect 'poses: player [0-9]+: its own body' 25
reject 'degraded: fallback pose (data unread|not playable)'
reject 'watchdog: game thread silent'
