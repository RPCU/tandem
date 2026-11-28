# As a guest in the host's moment: the host's V in a first-person cinematic of a vanilla scene (tier 4, its player's body sets read from the scene: none for the puppet's rig): the puppet is hidden and we watch through the host's eyes (f); over, our own V again
# shellcheck shell=bash disable=SC2317
ensure join
# front: the host stands 3 m in front of our V, so we share its moment.
peer host --mode front --body female --story tools/scenarios/fpp-pose-cinematic.story
expect 'in the session as player' 30
expect 'scene: the host.s scene begins' 20
expect 'poses: scene 14437112207150518066: [1-9][0-9]* body set\(s\) of its player, [1-9][0-9]* read: first person only' 30
expect 'poses: player [0-9]+: hidden, a first-person pose' 10
expect 'spectate: (watching .*our V parked: |still watching, now )\(f\) the host.s V in a pose only its first-person body has' 15
pause 3
# To look at: the picture is the host's view (behind and above the mock
# player), "Watching through tandem-peer's eyes." once, the host's puppet
# not in it.
shot fpp-pose-cinematic
cmd story spectate report
expect 'watching true \(why: \(f\)' 5
expect 'spectate: our own V again \(the reason is over: \(f\)' 30
expect 'poses: player [0-9]+: its own body' 10
reject 'degraded: fallback pose (data unread|not playable)'
reject 'watchdog: game thread silent'
