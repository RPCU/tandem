# As a guest, our car driven into a parked street car the host's game runs: it gives way on our screen, the push is told to the host's game, and it is led back
# shellcheck shell=bash disable=SC2317,SC2154
# traffic.md, "A ram" (TandemVehicleMoves.Ramming, RamTold). The mock host's
# car never moves for the push, so it comes back.
# On the raised road by the test field, straight east for 300 m: the car
# stands across it 25 m east of our V (it stood behind a heap of rubbish,
# 2026-12-27: our car never reached it).
# To look at: wheels-ram-street-hit: the street car knocked aside, ours
# slowed as by a car, not stopped dead.
ensure join
cmd god on
at jumps-street
host_world - --mode idle --body female --traffic 1 --parked-east 25
expect 'in the session as player' 30
expect 'street: vehicle [0-9]+ .* \(flags 1\) spawning at' 30
at_car=$(since | grep -oE 'street: vehicle [0-9]+ .* \(flags 1\) spawning at \([-0-9., ]+\)' | tail -1 | grep -oE '\([-0-9., ]+\)$' | tr -d '(),')
take_car
{
  echo 'limit 30'
  echo 'needs veh == 1'
  echo 'calibrate steer'
  echo "drive $(awk '{ print $1, $2 }' <<<"$at_car") speed 9"
  echo 'trigger lt 1 2'
} >"$out/ram-street.pilot"
mark
$game pilot run "$out/ram-street.pilot" >"$out/pilot-ram-street.log" 2>&1 &
driver=$!
expect 'street: our car hit vehicle [0-9]+: it gives way here \([0-9.]+ m/s\)' 30
shot wheels-ram-street-hit
wait "$driver" || true
pause 5 # settle: led back (at most 4 s once free for 0.6 s)
note "$(since | grep -oE 'street: our car hit vehicle .*' | head -3 | tr '\n' ';')"
happened "$(since | grep -c 'street: our car hit vehicle')" "hits of ours on the host's street car"
cmd god off
reject 'vehicle [0-9]+ blows up'
reject 'watchdog: game thread silent'
