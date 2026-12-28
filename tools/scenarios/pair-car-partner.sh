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
# drive_into SPEED: a new start on the same lane, the partner 40 m ahead in it.
drive_into() {
  local speed=$1 car_at stood_at line drives
  at jumps-street
  pat "$(spot jumps-street | awk '{ a = $4 * atan2(1, 1) / 45; printf "%.2f %.2f %.2f %s", $1 - 40 * sin(a), $2 + 40 * cos(a), $3, $4 }')"
  pcmd god heal
  take_car
  await_value driver '~' ' seat_front_left ' 30 mounted player 1
  query car_at position
  pquery stood_at position
  {
    echo 'limit 40'
    echo 'needs veh == 1'
    echo 'calibrate steer'
    # (Past them: `drive` stops steering 6 m short of its place.)
    echo "optional drive $(awk -v a="$car_at" -v b="$stood_at" 'BEGIN { split(a, p, " "); split(b, q, " "); dx = q[1] - p[1]; dy = q[2] - p[2]; d = sqrt(dx * dx + dy * dy) + 0.01; printf "%.2f %.2f", q[1] + 25 * dx / d, q[2] + 25 * dy / d }') speed $speed timeout 25"
    echo 'trigger lt 1 3'
  } >"$out/into-$speed.pilot"
  mark
  pmark
  cmd touch probe 28 puppet 1
  pcmd touch probe 28 v 1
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
  $game pilot run tools/pilot/routines/stop-and-leave.pilot >"$out/leave-$speed.log" 2>&1 || true
}
drive_into 4
drive_into 12
happened 2 'drives of our car into the partner'
# (Asked once both are measured: the ragdoll on, they are the comparison.)
expect_value "$lost" = 0
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
cmd god off
pcmd god off
cmd police on
pcmd police on
