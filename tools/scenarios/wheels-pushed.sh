# As host, at the wheel of our standing car: the guest's car pushes it, a contact our game did not feel itself, and our real car moves by the push
# shellcheck shell=bash disable=SC2317,SC2154
# vehicle-combat.md, "Two players' cars": the driver's game sends the push its
# car gave (VehicleBump), the other gives it to its real car 0.4 s later when
# it did not feel the contact (BumpLedger, PhysicalImpulseEvent). The mock
# player sends one of 2.5 m/s to the north every 6 s (--bump), its own car
# elsewhere, so our game feels nothing. Never seen in game before this: the
# release notes said a partner's car is not pushed by ours.
# To look at: our car nudged, not flung.
ensure host
take_car
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --bump 6 --body female
expect 'joined \(player [0-9]+' 20
cmd wheels
expect 'wheels: our car (Vehicle\.|<TDBID:)[^ ]* \(health' 10
expect_peer 'our car pushed player 1.s car' 40
expect "wheels: player [0-9]+'s car pushed ours" 5
pause 3 # settle: at rest after the first push
mark
query was car player 1
expect "wheels: player [0-9]+'s car pushed ours" 10
pause 1.5 # measure: the way the push takes it
query now car player 1
moved=$(awk -v a="$was" -v b="$now" 'BEGIN { if (split(a, p, " ") < 3 || split(b, q, " ") < 3) { print -1; exit }; printf "%.2f", sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2 + (q[3] - p[3]) ^ 2) }')
note "a push of 2.5 m/s moved our car $moved m"
shot wheels-pushed
expect_value "$moved" '>=' 0.15
expect_value "$moved" '<=' 8
happened 2 'pushes of a partner'"'"'s car on ours'
reject 'watchdog: game thread silent'
