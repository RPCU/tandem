# A join of the co-op menu into the host's cutscene (story-coop.md decision 6): behind the loading screen, then black until our watch begins, watching the host's view from the first frame. The game hosts again at the end
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure host
game_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
here=$(ip -4 -o route get "$game_ip" | awk '{ for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1) }')
cmd coop leave
expect 'coop: left the session' 10
peer host --mode region --region-far 300 --region-walk-at -1 --region-npcs 0 --body male --story tools/scenarios/coop-arrive-cutscene.story
cmd coop join "$here:27450"
expect 'in the session as player [0-9]+' 20
expect 'arrival: joining tandem-peer behind the fast travel.s loading screen \([0-9]+ m\), watching its moment' 30
expect 'travel: the fast travel.s loading screen is over' 60
expect 'arrival: into the host.s moment: black until we watch it' 5
expect 'spectate: watching .*our V parked: \(a\) a cutscene' 10
shot coop-arrive-cutscene
reject 'curtain: black too long, lifted'
reject 'arrival: given up'
cmd coop leave
expect 'coop: left the session' 10
cmd coop host
expect 'session: starting as host on UDP 27450' 10
$game stop >/dev/null
