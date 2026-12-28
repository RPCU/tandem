# Two games: the host drives its car into the partner on foot, at 4 then at 12 m/s: what the touch does to the car, and to the partner's body on both games; the body stays ours, up or down
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# Compared with the ragdoll on and off (vehicles.md, "What took it"): a car that
# stops dead at a partner with it off, and did not with it on, is a harm. The notes
# hold both games' measures (TouchProbe.reds), before any check.
# To look at: pair-car-partner-4, -12 (and -partner): the car at the partner.
ensure host
at jumps-street
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
cmd police off
pcmd police off
# Hurt, never killed: a partner down would lie by its own rules.
cmd god immortal
pcmd god immortal
lost=0
# drive_into SPEED METRES: our car, at the wheel already, into the partner put that far
# ahead of it in its lane. (Put there first, they stopped the lane's traffic between
# the two, and our car stood behind it: 2026-12-28.) The lane goes due east and climbs
# 3 cm a metre (62.44 at x -939.9, 63.80 at -869.7).
drive_into() {
  local speed=$1 ahead=$2 car_at stood_at line drives
  query car_at car player 1
  # no ground: the lane ahead of the car, read from where the car stands
  pat "$(awk -v a="$car_at" -v d="$ahead" 'BEGIN { split(a, p, " "); printf "%.2f %.2f %.2f 90", p[1] + d, p[2], p[3] + 0.03 * d + 0.3 }')"
  pcmd god heal
  query car_at car player 1
  pquery stood_at position
  {
    echo 'limit 30'
    echo 'needs veh == 1'
    # (No `calibrate steer`: it swerves out of the lane. Past them: `drive` stops
    # steering 6 m short of its place.)
    echo "optional drive $(awk -v b="$stood_at" 'BEGIN { split(b, q, " "); printf "%.2f %.2f", q[1] + 25, q[2] }') speed $speed timeout 16"
    echo 'trigger lt 1 3'
  } >"$out/into-$speed.pilot"
  mark
  pmark
  cmd touch probe 22 puppet 1
  pcmd touch probe 22 v 1
  $game pilot run "$out/into-$speed.pilot" >"$out/pilot-into-$speed.log" 2>&1 &
  drives=$!
  # The car within 6 m of them: the picture, about at the touch.
  for _ in $(seq 1 50); do
    query near car player 1
    if awk -v a="$near" -v b="$stood_at" 'BEGIN { split(a, p, " "); split(b, q, " "); exit !(sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) < 8) }'; then break; fi
    sleep 0.2 # settle: the car on its way, asked again
  done
  shotpair "pair-car-partner-$speed"
  wait "$drives" || true
  expect "touch probe: player [0-9]+'s body: " 35
  expect_partner 'touch probe: our V: ' 15
  line=$(since | grep -aoE "touch probe: player [0-9]+'s body: .*" | tail -1)
  note "at $speed m/s, on our game: $line"
  note "at $speed m/s, on theirs: $(psince | grep -aoE 'touch probe: our V: .*' | tail -1)"
  [[ $line != *'never touched'* ]] || fail "staging: the car missed the partner at $speed m/s"
  since | grep -aE "puppet [0-9]+: controller detached|player [0-9]+: our controller (gone|back)|player [0-9]+: on foot, its body frozen|own hit on [0-9]+ left to their game \(type 0\)" |
    tail -6 | while read -r line; do note "$line"; done
  if since | has -E "puppet $pid: controller detached"; then lost=$((lost + 1)); fi
}
take_car
query seated mounted
[[ $seated == *seat_front_left* ]] || fail "staging: our V is not at the wheel: $seated"
drive_into 4 16
drive_into 12 38
$game pilot run tools/pilot/routines/stop-and-leave.pilot >"$out/leave.log" 2>&1 || true
happened 2 'drives of our car into the partner'
# (Asked once both are measured: the ragdoll on, they are the comparison.)
expect_value "$lost" = 0
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
cmd god off
pcmd god off
cmd police on
pcmd police on
