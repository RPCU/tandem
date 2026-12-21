# As a guest whose own save holds a quest's fast travel lock: joining the host 300 m away is not held by it (its story waits in the session)
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
ensure join
cmd teleport home
peer host --mode mirror --offset 300,0,0 --body male
expect 'in the session as player' 30
cmd regroup lock
expect 'travel: \(test\) our quest.s fast travel lock on' 5
cmd regroup tandem-peer
expect 'travel: our own fast travel locks are on \(tandem_test_lock: our story.s, held in the session\): not for a join' 5
expect 'travel: regroup with tandem-peer: on the way' 5
expect 'travel: arrived next to tandem-peer' 60
reject 'travel: cannot join tandem-peer: fast travel is locked here'
reject 'travel: still black'
cmd regroup unlock
expect 'travel: \(test\) our quest.s fast travel lock off' 5
reject 'watchdog: game thread silent'
