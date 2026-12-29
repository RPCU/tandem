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
# drive_into SPEED METRES PAST: our car, at the wheel already, into the partner put so
# many METRES ahead of its nose's way, on to PAST metres beyond them. (Put there first,
# they stopped the lane's traffic between the two; due east, the car turned round
# first: it parks on either side of the road, facing its lane's way. 2026-12-28.)
printf 'limit 10\nneeds veh == 1\nshow\n' >"$out/heading.pilot"
drive_into() {
  local speed=$1 ahead=$2 past=$3 car_at stood_at line drives hx hy placed
  $game pilot run "$out/heading.pilot" >"$out/pilot-heading-$speed.log" 2>&1 || true
  hx=$(grep -aoE ' hx=-?[0-9.]+' "$out/pilot-heading-$speed.log" | tail -1 | cut -d= -f2)
  hy=$(grep -aoE ' hy=-?[0-9.]+' "$out/pilot-heading-$speed.log" | tail -1 | cut -d= -f2)
  [ -n "$hx" ] && [ -n "$hy" ] || fail "staging: the pilot does not say where our car faces ($out/pilot-heading-$speed.log)"
  query car_at car player 1
  # (The road climbs eastward by 2 to 3 cm a metre: never under it.)
  # no ground: the lane ahead of the car, read from where the car stands
  pat "$(awk -v a="$car_at" -v d="$ahead" -v hx="$hx" -v hy="$hy" 'BEGIN { split(a, p, " "); up = hx > 0 ? 0.03 * d * hx : 0; printf "%.2f %.2f %.2f %.1f", p[1] + d * hx, p[2] + d * hy, p[3] + up + 0.3, atan2(hx, -hy) * 45 / atan2(1, 1) }')"
  pcmd god heal
  query car_at car player 1
  pquery stood_at position
  note "our car at $car_at faces $hx $hy, the partner at $stood_at: $(awk -v a="$car_at" -v b="$stood_at" -v hx="$hx" -v hy="$hy" 'BEGIN { split(a, p, " "); split(b, q, " "); dx = q[1] - p[1]; dy = q[2] - p[2]; printf "%.1f m ahead, %.1f m to its side", dx * hx + dy * hy, dx * hy - dy * hx }')"
  placed=$(awk -v a="$car_at" -v b="$stood_at" -v hx="$hx" -v hy="$hy" 'BEGIN { split(a, p, " "); split(b, q, " "); dx = q[1] - p[1]; dy = q[2] - p[2]; s = dx * hy - dy * hx; print (dx * hx + dy * hy > 6 && s < 1 && s > -1) ? "ok" : "off" }')
  [ "$placed" = ok ] || fail "staging: the partner does not stand ahead of our car"
  {
    echo 'limit 30'
    echo 'needs veh == 1'
    # (`drive` eases off from 1.5 s of its speed before its place.)
    echo "optional drive $(awk -v b="$stood_at" -v d="$past" -v hx="$hx" -v hy="$hy" 'BEGIN { split(b, q, " "); printf "%.2f %.2f", q[1] + d * hx, q[2] + d * hy }') speed $speed timeout 16"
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
drive_into 4 16 14
drive_into 12 38 28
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
