# As a guest, a host of another tandem release (protocol 26) refuses our join in words: our game says why on screen and stops trying; a host of this release is joined again after
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-29 (sweep)
# release.md (a join compared at the Hello); the mock host plays a game of
# another release (--protocol 26): its refusal names its protocol.
# To look at: the "Could not join" notice naming the host's release.
ensure join
host_world - --mode idle --body female --protocol 26
expect_peer 'we speak protocol 26 \(this build: [0-9]+\)' 10
# patterns: the refusal's words are the host's (its proto::Refused, the mock's
# compat::RefusalForGuest), come over the wire: the collector does not follow them
expect 'session ended: refused: your tandem speaks protocol [0-9]+, the host.s \([^)]*\) protocol 26: both players need the same tandem release' 30
# patterns: the host's refusal, as above
expect 'not joining again: refused: your tandem speaks protocol' 10
# patterns: the host's refusal, as above
expect 'notice: Could not join: your tandem speaks protocol [0-9]+, the host.s \([^)]*\) protocol 26' 10
expect_peer 'could not join: their tandem .*speaks protocol [0-9]+, yours \([^)]*\) protocol 26' 10
shot release-protocol-guest
reject 'in the session as player'
pkill -x tandem-peer
# Back to a host of this release: co-op asked to join again, it does.
address=$(remote "sed -n 's/^address *= *//p' '$dir/red4ext/plugins/tandem/tandem.ini'" | head -1)
[ -n "$address" ] || fail "tandem.ini names no host address"
mark
host_world - --mode idle --body female
cmd coop join "$address:$port"
expect 'in the session as player' 60
reject 'watchdog: game thread silent'
