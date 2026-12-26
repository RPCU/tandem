# As host: the mock player vanishes (no goodbye) and our game loads a save while its place is kept: the new world's scripts are told it is away and make no body for it; a game under its name joins again and gets one
# shellcheck shell=bash disable=SC2317
# session.md, "A save loaded inside the session": before, the welcome told
# again said it joined, and a body of nobody stood by our V until its 180 s
# were over.
ensure host
address=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
peer join "$address:27450" --mode mirror --offset 2,0,0 --body female --name comeback --vanish-at 20
expect 'comeback joined \(player [0-9]+' 20
expect 'puppet [0-9]+: controller handed to the engine' 30
expect_peer 'vanishing \(--vanish-at\)' 30
expect 'player [0-9]+ away: silent past the timeout' 15
mark
cmd test reload
expect 'test reload: loading our last save' 10
expect 'session: a world loaded inside the session: our scripts are new, told the session again' 120
expect 'session: player [0-9]+ \(comeback\) is still away: our new scripts told so' 10
expect 'coop notice: comeback lost the connection' 10
expect 'story: hosting the story' 15
# Past the check of puppets' 2 s and V's bodies' first second.
sleep 6
reject 'spawning comeback \(player'
reject 'player [0-9]+ left'
# Its game "restarts": the same name, within the 180 s its place is kept.
peer2 join "$address:27450" --mode mirror --offset 2,0,0 --body female --name comeback
expect 'player [0-9]+ back from away \(comeback\)' 30
expect 'coop notice: comeback is back' 5
expect 'spawning comeback \(player' 10
expect 'puppet [0-9]+: controller handed to the engine' 30
reject 'coop notice: comeback (joined|left) the session'
reject 'session: starting as host'
reject 'watchdog: game thread silent'
