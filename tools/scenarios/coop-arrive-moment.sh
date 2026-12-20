# A join of the co-op menu into the host's staged conversation (story-coop.md decision 6): our V lands at the scene's edge behind the loading screen, in the host's moment from its own eyes, not watching. The game hosts again at the end
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure host
game_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
here=$(ip -4 -o route get "$game_ip" | awk '{ for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1) }')
cmd coop leave
expect 'coop: left the session' 10
peer host --mode region --region-far 300 --region-walk-at -1 --region-npcs 0 --body male --story tools/scenarios/coop-arrive-moment.story
cmd coop join "$here:27450"
expect 'in the session as player [0-9]+' 20
expect 'arrival: joining tandem-peer behind the fast travel.s loading screen \([0-9]+ m\), at its scene.s edge' 30
expect 'travel: screen restored' 60
expect 'travel: arrived next to tandem-peer' 10
await_report 10 'in the host.s moment true, watching false' story spectate report
shot coop-arrive-moment
reject 'arrival: into the host.s moment: black'
reject 'spectate: watching'
reject 'arrival: given up'
cmd coop leave
expect 'coop: left the session' 10
cmd coop host
expect 'session: starting as host on UDP 27450' 10
$game stop >/dev/null
