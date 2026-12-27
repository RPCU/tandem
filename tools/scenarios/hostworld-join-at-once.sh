# With real saves: a guest leaves, and joins again as its own world has just loaded: the join waits until the last session's gains are given and saved and our own world is saved, then has the host's world; the game killed later, the gains are there, once
# shellcheck shell=bash disable=SC2317,SC2154
# docs/architecture/progression.md, "The trip home", 1. Instance c,
# 2026-12-27: joined 0.9 s after the load, under the game's own save lock, the
# whole session ran without the host's world and the gains were given inside it,
# in no save; another session begun then removed their record from the disk (a
# build before the mend, TANDEM_GO_ON=1: "is in this save already: done with",
# and the money of the last check is what it was before the session).
# It leaves 555 eddies more on the instance's V.
ensure host host_world=on saves=on
game_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
here=$(ip -4 -o route get "$game_ip" | awk '{ for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1) }')
cmd coop leave
expect 'coop: left the session' 10
allow_fallback "host entry"
peer host --mode front --body male
mark
cmd coop join "$here:27450"
expect 'home: in the host.s world; our V.s record begins' 60
query before money
query cash vitem cash 555
pause 6 # settle: the record's 5 s write holds them
mark
cmd coop leave
expect 'save: home: loading our own save' 30
expect 'home: a co-op record of our V waits on disk' 120
cmd coop join "$here:27450"
staged
expect 'host world: the join waits to save our own world' 5
expect 'home: our V.s co-op gains are given and saved' 40
expect 'host world: our own world is saved: joining now' 20
expect 'home: in the host.s world; our V.s record begins' 30
happened "$(since | grep -cE 'host world: (the join waits|our own world cannot be saved now)' || true)" 'join asked as our own world had just loaded'
reject 'host world: our own world cannot be saved now'
reject 'home: no save of our own world before this session'
query money_in money
expect_changed "$before" "$money_in" +555
# Out, and another session begun in this world; then the game is killed.
mark
cmd coop leave
expect 'story: off \(no session\)|home: a co-op record of our V waits on disk' 120
await 'home: our V.s co-op gains are given and saved' 40 >/dev/null || true
mark
cmd coop host
expect 'session: starting as host' 60
pause 2 # settle: the story side begun, its records read
reject 'home: vrecord-[0-9]+\.txt is in this save already: done with'
pkill -x tandem-peer
$game stop >/dev/null
ensure host host_world=on saves=on
expect 'playing' 120
pause 15 # settle: a record waiting is given within it
query after money
expect_changed "$before" "$after" +555
