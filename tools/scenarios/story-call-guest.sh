# As a guest 60 m from the host on a story call: nothing of it is ours until we join it from the phone; hung up and back twice, its lines come and go with us; the host is told nothing; its next call is not ours again
# shellcheck shell=bash disable=SC2317
ensure join
peer host --mode mirror --offset 60,0,0 --body male --story tools/scenarios/story-call-guest.story
expect 'in the session as player' 30
expect 'coop notice: .*\[Phone-HostOnCall\]' 20
reject 'subtitle: shown'
# Joined from the phone's own list, its first row.
cmd phone open
expect 'phone: the contacts list shows [0-9]+ player\(s\) first' 10
mark
cmd phone pick "Join tandem-peer's call"
expect 'phone: the host.s call taken here' 5
expect 'phone: call with tandem_test started' 5
expect 'subtitle: shown' 6
# Hung up, and back, twice.
turns=0
for _ in 1 2; do
  mark
  cmd phone hostcall
  expect 'phone: the host.s call hung up here \(the host.s goes on\)' 5
  expect 'phone: call with tandem_test off our phone' 5
  mark
  pause 5 # settle: a line of the host's comes every 4 s, and none may show
  reject 'subtitle: shown'
  cmd phone hostcall
  expect 'phone: call with tandem_test started' 5
  expect 'subtitle: shown' 6
  turns=$((turns + 1))
done
expect 'phone: call with tandem_test ended' 30
happened "$turns" 'times hung up on the host and back'
mark
# Another call: a new one, the host's alone.
pause 9 # settle: the second call rings and ends (50 s to 58 s of the story); our phone shows none of it
reject 'phone: call with other_test started'
reject 'phone: our answer sent'
reject 'watchdog: game thread silent'
# A human checks once: the call's row on top of the phone's list, the game's own
# call view opening and closing each time, "Hang up" on the reject key held, no
# voice after it, the line picked up where it is as we come back.
