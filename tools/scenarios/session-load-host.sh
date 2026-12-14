# The host loads a save inside the session: the session goes on, the new world's scripts are told it again (the welcome, the guest), the guest's puppet comes back and the story is hosted anew
# shellcheck shell=bash disable=SC2317
# research §13.349: every script system is new after a load and no player
# detach comes; before 2026-12-14 the host spawned no puppet for its guest
# and hosted no story after it (a play session's log of 2026-11-23).
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
expect 'puppet [0-9]+: controller attached' 30
mark
cmd test reload
expect 'test reload: loading our last save' 10
expect 'session: a world loaded inside the session: our scripts are new, told the session again' 120
expect 'session: our world anew, the welcome told again \(player 1, 1 other\(s\), 0 story message\(s\), [0-9]+ street vehicle\(s\) of the old world said gone\)' 10
expect 'story: hosting the story' 15
expect 'story: tandem-peer joins the story' 5
expect 'puppet [0-9]+: controller attached' 60
reject 'session: starting as host'
reject 'watchdog: game thread silent'
