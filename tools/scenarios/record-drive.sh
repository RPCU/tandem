# Not a test: records recordings/play/drive.tplay for seat-moves (our V calls its car, walks to it, gets in, drives, gets out by the door, walks off), then tools/game.sh fetch-play drive
# shellcheck shell=bash disable=SC2317,SC2154
# The recording starts before the call, so it holds the call (OwnCar: the
# car's copy on the other game from then on) and the parked car's state
# before the seat. Where the car parks, V is put 10 m from it (it parked
# 41 m off, and a walk of 35 m stuck on the test field's props, 2026-12-21)
# and walks to its door; the pilot drives (tools/pilot/routines/drive.pilot
# from its wait for the car on). Recorded 2026-12-21 on 2.51: 64 s.
ensure host
mkdir -p "$out"
cmd record start drive
expect 'record start drive: asked' 5
pause 2
$game pilot run tools/pilot/routines/summon-car.pilot >"$out/pilot-summon.log" 2>&1 || fail "no car called"
await_report 60 'garage cars: ours [^ ]+ .* said parked' garage cars
query car summons ours
[ "$car" != none ] || fail "our car is not in its world"
query here position
# The car's spot, and V's 10 m from it on V's side, facing it.
read -r cx cy tx ty tz yaw < <(awk -v c="$car" -v h="$here" 'BEGIN { split(c, p, " "); split(h, q, " "); dx = q[1] - p[1]; dy = q[2] - p[2]; d = sqrt(dx * dx + dy * dy); if (d < 0.1) { dx = 1; dy = 0; d = 1 }; x = p[1] + dx / d * 10; y = p[2] + dy / d * 10; printf "%.2f %.2f %.2f %.2f %.2f %.1f\n", p[1], p[2], x, y, p[3] + 0.3, atan2(-(p[1] - x), p[2] - y) * 45 / atan2(1, 1) }')
at "$tx $ty $tz $yaw"
pause 2
{
  echo "limit 480"
  echo "walk $cx $cy within 3 pace walk timeout 40"
  sed -n '/^until car > 0/,$p' tools/pilot/routines/drive.pilot
} >"$out/record-drive.pilot"
pilot "$out/record-drive.pilot"
pause 8
cmd record stop
pause 3
$game fetch-play drive || fail "the recording did not come back (tools/game.sh fetch-play drive)"
