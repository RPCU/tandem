# As a guest, grouped: the host's game says our use is its own to do (the mock host says host-only); the notice names the host, the second use is refused here without asking, and the prompt is greyed
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-22 (sweep)
# Where: INTERACT_AT (a fixture or "X Y Z", default v-door, testing.md
# "Fixtures": V's own door, a placed device, within 200 m).
ensure join
peer host --mode idle --body male --interact-answer host-only
expect 'in the session as player' 30
expect 'devices: following [0-9]+ around us \(guest\)' 30
at "${INTERACT_AT:-v-door}"
# Beside the nearest door (V's own at v-door): the device the uses below take.
cmd device goto door
expect 'devices: at door [0-9a-f]+ [A-Za-z]+: ' 10
mark
cmd story interact use device door
expect 'interact: asked the host about ' 10
expect_peer "interact: player [0-9]+'s use of [0-9a-f]+: host only" 10
expect 'interact: the host: .* host only' 10
expect 'coop notice: .* must do this \[Interact-HostOnly\]' 10
# Known now: refused here at once, the host not asked again. (Our own copy
# opened at the first use and moves for a second or so: a door that moves
# offers nothing, DoorControllerPS.IsBusy; used again until it offers it.)
await_report 10 'interact: .* is the host.s to do' story interact use device door
pause 2 # settle: the host must not be asked again (asked stays 1)
cmd story interact
expect 'interact: 1 asked, 0 waiting; answers performed 0, host only 1' 10
shot interact-guest-hostonly
reject 'interact: no answer about'
reject 'watchdog: game thread silent'
