# As host, at the wheel of an armed vehicle (a Basilisk, a car with mounted guns): a guest takes our vehicle's gun; where it aims and fires, our real vehicle fires (seen and heard here and by everyone), and what those shots hit is the guest's game's, never ours; then the turret look-at probe
# shellcheck shell=bash disable=SC2317
# Our V calls an armed car of its garage and takes the wheel (garage armed,
# then take_car: the pilot's summon-car and mount-car). A test save with no
# armed car unlocked gets one for this run ("unlocked for the test (was
# locked)"), locked again by the next test reset, saves refused meanwhile.
ensure host
cmd garage armed
expect 'garage: our armed car [^ ]+ is the active vehicle' 5
note "armed car: $(since | grep -oE 'garage: our armed car [^ ]+ (unlocked for the test|is the active)' | head -1)"
take_car
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode ghost --body female \
  --gunner 5
expect 'joined \(player [0-9]+' 20
expect 'wheels: our car is ' 30
# It asks for our gun: ours to give.
expect_peer 'gunner: the seat is ours' 30
expect 'wheels: vehicle 1: gunner [0-9]+' 10
# Its shots: our real guns fire where it aimed.
expect_peer 'gunner: fire' 10
expect 'wheels: our vehicle 1 fires for its gunner, player [0-9]+ \(1 shot\(s\), armed (true|false)\)' 10
note "armed: $(since | grep -oE 'armed (true|false)' | tail -1)"
shot gunner-turret-fire
# The probe (research/engine/vehicles.md §13.70): a look-at on a part of
# the vehicle's rig turns its turret to the gunner's aim, if the part is
# the turret's. Look for the barrel following the guest's slow sweep.
cmd wheels turret turret
expect 'wheels: turret look-at part turret' 5
pause 4 # settle: the screenshot shows the barrel turned to the gunner's aim
shot gunner-turret-look
cmd wheels turret off
cmd wheels
expect 'wheels: our car .* [1-9][0-9]* turret shots for a gunner' 10
expect_peer 'gunner: left the seat' 30
reject 'watchdog: game thread silent'
