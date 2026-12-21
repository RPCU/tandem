# As host, at the wheel of an armed vehicle (a Basilisk, a car with mounted guns): a guest takes our vehicle's gun; where it aims and fires, our real vehicle fires (seen and heard here and by everyone), and what those shots hit is the guest's game's, never ours; between shots our guns follow its aim
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instance c)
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
# Our car as the wheels know it: "our car is" is said once per car, not
# again for the same summoned car after an earlier scenario (2026-12-20).
cmd wheels
expect 'wheels: our car (Vehicle\.|<TDBID:)[^ ]* \(health' 10
# It asks for our gun: ours to give.
expect_peer 'gunner: the seat is ours' 30
expect 'wheels: vehicle 1: gunner [0-9]+' 10
# Its shots: our real guns fire where it aimed.
expect_peer 'gunner: fire' 10
# A car whose guns are mounted (its driver combat MountedWeapons): one
# that only lists weapons in its record has none to fire or aim (the
# Caliburn, armed false, 2026-12-20).
expect 'wheels: our vehicle 1 fires for its gunner, player [0-9]+ \(1 shot\(s\), armed true\)' 10
shot gunner-turret-fire
# Between shots our guns turn to its aim (research/engine/vehicles.md
# §13.407): the engine's aim point is the gunner's at each update.
expect 'wheels: our vehicle 1 aims its guns for its gunner, player [0-9]+' 10
pause 4 # settle: the screenshot shows the barrel turned to the gunner's sweep
shot gunner-turret-aim
cmd wheels
expect 'wheels: our car .* [1-9][0-9]* turret shots for a gunner, [1-9][0-9]* gun aims' 10
reject 'vehicle turret aim is off'
expect_peer 'gunner: left the seat' 30
reject 'watchdog: game thread silent'
