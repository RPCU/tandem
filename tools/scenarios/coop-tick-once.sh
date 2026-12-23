# A session begun from the co-op menu's own path in a running game (hosting, then joining the mock player): one script tick an engine frame, never two
# shellcheck shell=bash disable=SC2317
# netcode.md, "One tick a frame": a session begun inside a tick (the menu's
# Host and Join, `cmd coop host|join` the same path) left the old tick's
# next one on the new chain, and every tick ran twice a frame (a guest's 578
# script ticks for 289 engine frames, 2026-12-23). The scenarios host
# through tandem.ini, at the attach, outside any tick: none saw it. The
# check (ScriptTickBegin, observer::TickTwice) says it in 5 doubled frames
# and registers `tick twice`, which fails this scenario on its own.
ensure host
game_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
# The game's own port: the Steam game's 27450, an instance's 27550 (game.sh).
gport=${TANDEM_GAME_PORT:-$([ "${TANDEM_INSTANCE:-a}" = main ] && echo 27450 || echo 27550)}
here=$(ip -4 -o route get "$game_ip" | awk '{ for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1) }')
# Hosting from the menu, in the running game.
cmd coop leave
expect 'coop: left the session' 10
cmd coop host
expect "session: starting as host on UDP $gport" 10
pause 3 # settle: a second chain would be said within its first 5 frames; 3 s of frames without it
reject 'tick: our script tick ran twice in one engine frame'
# Joining the mock player from the menu, as a guest does.
cmd coop leave
expect 'coop: left the session' 10
peer host --mode front --body male
cmd coop join "$here:$gport"
expect 'session: starting as join of' 10
expect 'in the session as player [0-9]+' 20
pause 3 # settle: 3 s of frames, as above
reject 'tick: our script tick ran twice in one engine frame'
cmd coop leave
expect 'coop: left the session' 10
# Hosting again, as tandem.ini has it.
cmd coop host
expect "session: starting as host on UDP $gport" 10
reject 'watchdog: game thread silent'
