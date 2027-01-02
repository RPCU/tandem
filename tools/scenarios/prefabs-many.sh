# As a guest: a host whose quests have 600 prefabs on (a late save; the message held 256 until protocol 58) is heard whole and every one loaded, and all go when the session ends
# shellcheck shell=bash disable=SC2317
# The refs are made up (as prefabs-guest's): the streaming answers "unknown"
# and nothing appears; the message, the mirror and the handler are the real ones.
refs=$(for ((i = 1; i <= 600; i++)); do printf '7a3d0c5e9b1f%04x,' "$i"; done)
ensure join
peer host --mode front --body male --prefabs "${refs%,}"
expect 'in the session as player' 30
expect 'prefabs: the host.s quests have 600 prefab\(s\) on' 15
expect 'prefabs: 600 of the host.s on, 0 off \(grouped\)' 5
happened 600 "prefabs of the host's loaded"
cmd story prefabs
expect 'the host.s set 600, 600 of them ours' 5
mark
pkill -x tandem-peer
expect 'session ended' 60
expect 'prefabs: 0 of the host.s on, 600 off \(leave\)' 20
reject 'watchdog: game thread silent'
