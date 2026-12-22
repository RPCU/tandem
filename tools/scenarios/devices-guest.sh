# As a guest: V opens a door at once and the host follows; the host closes it here; leaving puts our own world back
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instance a)
# Where: DEVICES_AT ("X Y Z", default V's flat: its own door is 200 m around).
ensure join
# Our door shut before the session begins: the session's first look at it
# is our own state, put back at the leave. The test field's door opens and
# shuts by itself: read open as the session began, the leave had nothing to
# put back (2026-12-21).
moved teleport "${DEVICES_AT:-home}"
cmd device goto door
expect 'devices: at door [0-9a-f]+ [A-Za-z]+: ' 10
cmd device close door
pause 2 # settle: the door shut before the session's first look (no line when it was shut already)
peer host --mode idle --body female --device-answer closed --device-after 3
expect 'in the session as player' 30
expect 'devices: following [0-9]+ around us \(guest\)' 30
await_report 14 'devices: [0-9]+ followed, [1-9][0-9]* in our world' device
mark
# V opens it: open here at once, and a request to the host.
cmd device open door
expect 'devices: [0-9a-f]+ [A-Za-z]+ changed here \([a-z]+, [a-z+]*open[a-z+]*, value -?[0-9]+\): asked of the host' 10
expect_peer 'device [0-9a-f]+ \(0x[0-9a-f]+\): [a-z]+, [a-z+]*open[a-z+]*, value -?[0-9]+ operated by player [0-9]+: taken as said' 10
shot devices-guest-open
# The host closes it 3 s later: its word, played here (the door shuts).
expect_peer 'our device [0-9a-f]+ .* \(--device-answer\)' 10
expect 'devices: [0-9a-f]+ [A-Za-z]+ by player 1: [a-z]+, [a-z+]+, value -?[0-9]+, played' 10
pause 2 # settle: the screenshot shows the door shut
shot devices-guest-closed
reject 'devices: [0-9a-f]+ [A-Za-z]+ will not become'
# V opens it again and leaves the session: our own save's door comes back (closed).
cmd device open door
expect 'devices: [0-9a-f]+ [A-Za-z]+ changed here' 10
# Before the host's answer (3 s): left open, it has something to put back.
cmd coop leave
expect 'devices: session over, [0-9]+ followed, [1-9][0-9]* put back as our own save had them' 15
pause 2 # settle: the screenshot shows our own save's door back
shot devices-guest-left
reject 'watchdog: game thread silent'
# Back as the harness has a guest: joining the laptop again (the next
# scenario's mock host).
game_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
here=$(ip -4 -o route get "$game_ip" | awk '{ for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1) }')
cmd coop join "$here:27450"
expect 'session: starting as join of' 10
