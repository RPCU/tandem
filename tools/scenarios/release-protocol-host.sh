# As the host, a guest of another tandem release (protocol 26, then protocol 6's Hello that no later host decodes) is refused in words on both sides, and nobody joins
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-29 (sweep)
# release.md (a join compared at the Hello: the protocol first); the mock
# player plays a game of another release (--protocol, --hello-layout old).
# To look at: the notice on our screen naming the other release.
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --protocol 26
expect_peer 'we speak protocol 26 \(this build: [0-9]+\)' 10
expect 'notice: tandem-peer could not join: their tandem \([^)]*\) speaks protocol 26, yours \([^)]*\) protocol [0-9]+: both players need the same tandem release' 20
expect_peer 'your tandem speaks protocol 26, the host.s \([^)]*\) protocol [0-9]+: both players need the same tandem release' 10
shot release-protocol-host
reject 'joined \(player [0-9]+'
pkill -x tandem-peer
# A Hello of protocol 6's layout: only its version is read. The host shows
# one refused join's notice per 5 s at most (net_thread.cpp, JoinRefused):
# the second, 4 s after the first, went unshown (2026-12-14).
pause 6
mark
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --protocol 6 --hello-layout old
expect 'notice: A player could not join: their tandem speaks protocol 6, yours \([^)]*\) protocol [0-9]+' 20
expect_peer 'your tandem speaks protocol 6, the host.s ' 10
reject 'joined \(player [0-9]+'
pkill -x tandem-peer
# Still hosting, alone.
cmd coop status
expect 'coop: Hosting on port 27450' 10
reject 'watchdog: game thread silent'
