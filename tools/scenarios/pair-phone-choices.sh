# Two games: on a call between players, its choices are what the phone's row of that player offers (trade, go to them, ask them here, see through their optics, hang up last), drawn by the game's own choice widget on both games; one picked on either game is done there and ends the call on both, the link on but for Hang up
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# To look at (the shots): pair-call-choices, the game's holocall choices on
# our screen beside the call view, titled with the partner's name; on the
# partner's, the same with ours.
# (The test roles name our host's V Victor, the partner's Alan.)
ensure host link=ask
# The partner does not trade (trade = off): its rows differ from ours.
PARTNER_KEYS="trade=off"
partner_join
# The call: the partner calls from its phone (the row's Call: its own call
# view), we answer; each game's choices up.
call() {
  # The partner's consent at the join (or the last call's link) rang
  # already: off on both first, so that it asks again, and rings.
  cmd comms unlink Alan
  pcmd comms unlink Victor
  pause 2 # settle: the unlink reaches both games before the new request (no line when the link was off already)
  mark
  pmark
  pcmd phone call Victor
  expect 'holocall: ringing from .*: the phone.s own call' 20
  cmd comms accept
  expect 'holocall: on the call with .*: the phone.s own call' 5
  # The phone's rows of each game: ours with trade (the default), join,
  # ask, optics, hang up; the partner's without trade (its tandem.ini: off).
  expect 'choice: a call.s choices shown \(5 options\)' 5
  expect_partner 'choice: a call.s choices shown \(4 options\)' 10
}
call
await_report 7 'holocall: choices with .+: Trade \| Join .+ \| Ask .+ to join you \| See through .+.s optics \| Hang up \(drawn true\)' comms callhub
await_preport 7 'holocall: choices with .+: Join .+ \| Ask .+ to join you \| See through .+.s optics \| Hang up \(drawn true\)' comms callhub
shot pair-call-choices
pshot pair-call-choices-partner
# Ours picks "Ask NAME to join you": a regroup offer on theirs, the call
# over on both, the link kept. (The name read before the mark: the
# choices' line is the call's, before it.)
name=$(since | grep -oE 'holocall: choices with .+: Trade' | tail -1 | sed -E 's/holocall: choices with (.+): Trade/\1/')
[ -n "$name" ] || fail "no name in our call's choices (holocall: choices with NAME: Trade …)"
mark
pmark
cmd comms callpick Ask "$name" to join you
expect 'holocall: Ask .+ to join you chosen on the call with ' 5
expect 'choice: a call.s choices closed' 5
expect 'phone: invite .+: true' 5
expect_partner 'travel: offer [0-9]+ from .+ \(reason 1\)' 15
expect_partner 'holocall: the call with .+ ended by their pick \(an offer to join them\), the link stays' 5
expect_partner 'choice: a call.s choices closed' 5
pcmd comms holocall
expect_partner 'holocall: mode 0 ' 5
cmd comms holocall
expect 'holocall: mode 0 ' 5
# Again, and the partner picks "Hang up": the link breaks on both, the call
# is over on both.
call
# The partner's choices drawn before its pick.
await_preport 7 'holocall: choices with .+: Join .+ \| Ask .+ to join you \| See through .+.s optics \| Hang up \(drawn true\)' comms callhub
pcmd comms callpick Hang up
expect_partner 'holocall: Hang up chosen on the call with ' 5
expect_partner 'comms: hanging up on .+ \(link was 3\)' 5
expect 'comms: link with .+: 3 -> [12]' 10
await_report 13 'holocall: mode 0 ' comms holocall
pcmd comms holocall
expect_partner 'holocall: mode 0 ' 5
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
