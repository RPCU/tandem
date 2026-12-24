# Through a partner's optics, both ways (remote-views.md): our V looks through the mock player's eyes (held where it stands, a camera on its streamed view, our Activity a remote view of sort 5, the targeting look-at measured), then leaves; the mock player looks through ours (our view streams to it alone) for 10 s
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
ensure host
cmd teleport home
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male --link auto --optics-look 1 --activity-at 40 --activity-for 10
expect 'joined \(player [0-9]+' 20
expect 'comms: link with tandem-peer: [0-9] -> 3' 20
# Ours through its eyes: its view streams to us alone.
mark
cmd optics look tandem-peer
expect "optics: looking through tandem-peer.s optics \(player [0-9]+\), our V held where it stands" 5
expect_peer 'optics: player 1 looks through our optics' 10
expect 'optics: a camera for the partner.s view asked for' 10
expect 'optics: watching through the partner.s camera \(fov [0-9.]+\)' 10
expect 'optics: the partner.s puppet.s head hidden \([0-9]+ parts\), still shown 0' 5
# Our hold is our remote view's, never a scripted moment of ours.
reject 'spectate: our V is in a scripted moment'
# What the scanner aims along: the view's ray, or nothing in it (never our
# own V's eyes: optics own eyes would fail the scenario).
expect 'optics: the look-at follows (the optics view|nothing)' 10
cmd optics turn 30 10
expect 'optics: gaze turned to yaw -?[0-9.]+, pitch [0-9.]+' 5
query head optics head
expect_value "$head" '~' '^hidden [1-9][0-9]* still shown 0$'
shot optics-look
cmd optics report
expect 'optics: looking through player [0-9]+ \(camera live true, view heard true' 5
cmd optics off
expect 'optics: our own eyes again \(Optics-Left\)' 5
expect_peer 'optics: player 1 no longer looks through our optics' 10
# Its look through ours (--optics-look 1, 40 s in): our view goes to it
# alone while it looks, said on our screen.
expect 'optics: player [0-9]+ looks through our optics' 45
expect_peer "optics: player 1's view heard \(1 so far, fov [0-9]+\)" 10
expect 'optics: player [0-9]+ no longer looks through our optics' 20
expect_peer 'optics: our own eyes again \([0-9]+ view\(s\) heard\)' 5
reject 'watchdog: game thread silent'
