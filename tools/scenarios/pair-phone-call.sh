# Two games: the partner's link request rings on our phone as an NPC's call (the phone system's own call, its widget showing their name), answered it is the phone's call view, then it closes with the link on; our call to them shows as ours to an NPC
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-11-28 (#159)
# To look at (the shots): pair-phone-ring, the game's incoming-call widget
# with the partner's name and the outline of a person, as an NPC's call rings;
# pair-phone-ring-again, the same widget for their second request;
# pair-phone-on, the game's audio call view with their name.
ensure host link=ask
partner_join
# The partner's consent at the join rang already (and rang out while it
# joined): the partner asks again, a new request, which rings.
pcmd comms unlink Nova
pause 2 # settle: the unlink reaches both games before the new request (no line when the link was off already)
mark
pmark
pcmd comms link Nova
expect 'comms: showing the link request of ' 20
expect 'holocall: ringing from .*: the phone.s own call' 5
await_report 7 "holocall: mode 1 .*the phone: tandem_partner_[0-9]+ phase 1 theirs, contact .+ UIIcon.WardrobeOutfitSilhouette; the HUD's ring: [^ ]" comms holocall
shot pair-phone-ring
# Taken back and asked again within the first ring's own no-answer time (8 s):
# that ring's timer does not end this one (2026-12-27: it rang 0.4 s, and
# nothing was on the phone). Asked once the first ring's call view is gone,
# some 2.5 s after its end: until then the game itself stops that timer at the
# next ring (asked again after 2.50 s it rang on, after 2.57 s it did not).
pcmd comms unlink Nova
pause 4 # the call view closes (no line says it has)
mark
pcmd comms link Nova
expect 'holocall: ringing from .*: the phone.s own call' 5
pause 5 # past the first ring's time, within this one's
mark
await_report 2 "holocall: mode 1 .*the phone: tandem_partner_[0-9]+ phase 1 theirs, .*; the HUD's ring: [^ ]" comms holocall
shot pair-phone-ring-again
# Answered: the phone's own call view, then it closes, the link stays.
cmd comms accept
expect 'holocall: on the call with .*: the phone.s own call' 5
await_report 7 'holocall: mode 3 .*the phone: tandem_partner_[0-9]+ phase 2 ' comms holocall
shot pair-phone-on
# (Its choices up: 30 s, pair-phone-choices.)
expect 'holocall: the call with .* closed, the link stays' 35
cmd comms holocall
expect 'holocall: mode 0 .*the phone: tandem_partner_[0-9]+ phase 3 ' 5
expect_partner 'comms: link with .*-> 3' 10
# No quest woke: the partner's call wrote no phone fact, sent no story call.
reject 'phone: our call with tandem_partner'
reject 'degraded: fallback partner call'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
