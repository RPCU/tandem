# Proof, not for the film (the coordinator, 00:2x): Rook's gun from outside,
# no gangers: the car standing, Nova's camera close and turned round to
# Rook's door, Rook leans out, aims and fires twice ahead; two stills.
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
allow_fallback "workspot not entered"
showcase_session
at "${PLACE:-kabuki-east-road}"
pcmd test give "${GF_GUN:-Items.Preset_Lexington_Default}"
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
for _ in $(seq 1 15); do
  query pa position
  pause 1
  query pb position
  awk -v a="$pa" -v b="$pb" 'BEGIN { split(a, p, " "); split(b, q, " "); exit !(sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) < 0.2) }' && break
done
ride_near
pause 2
await_pvalue pworld = running 15 world
pcmd vehicle camera fpp
pcmd wheels draw
await_pvalue pmode = 2 10 weapons
cmd vehicle camera "${GS_CAM:-close}"
orbit=$(
  pilot_file nova-orbit <<P
limit 10
stick right ${GS_ORBIT:--0.8} 0
wait ${GS_ORBIT_SECS:-2.2}
stick right 0 0
wait 0.5
P
)
$game pilot run "$orbit" >"$out/pilot-nova-orbit.log" 2>&1 || note "orbit: $(tail -1 "$out/pilot-nova-orbit.log")"
fire=$(
  pilot_file rook-fire <<P
limit 15
needs veh == 1
wait 2
trigger rt 1 0.3
wait 0.6
trigger rt 1 0.3
wait 1
P
)
pilot_bg partner "$fire"
pause 1
shotpair gs-aim
pause 1
shotpair gs-fire
wait $! || note "rook's fire: $(tail -2 "$out/pilot-partner-rook-fire.log" | tr '\n' ' ')"
cmd puppet hands 2
note "hands: $(since | grep -E 'puppet hands' | tail -2 | tr '\n' ' ')"
if [ -n "${HP_STILLS:-}" ]; then cp "$out"/gs-*.png "$HP_STILLS"/ 2>/dev/null || true; fi
pcmd vehicle camera fpp
cmd vehicle camera fpp
reject_partner 'watchdog: game thread silent'
reject 'watchdog: game thread silent'
