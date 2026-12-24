# Two games: the distance each shows to the other V (the world label, the off-screen arrow's and party entry's text, read back from the widgets) against the true one (our V to the other V's own reported place) every second, standing, walking and sprinting, driving, one V high above the other, beyond the puppet's range, right after a teleport, in another world, as a passenger; a sample off by more than max(5 m, 5 %) fails
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instances a and c)
# needs two games
# The lines (Markers.reds): `markers distance: player P: true T m, puppet U
# m, mappin M m; party "TEXT" = N m shown|hidden ok|off; puppet ok|off;
# mappin ok|off` and, from each world label while asked, `markers distance:
# player P's world label "TEXT" = N m shown|hidden, true T m, the mappin's
# own M m: ok|off`. A hidden text is not judged (the party entry writes its
# distance only while the V is off screen). The puppet's and the mappin's
# own distances are noted, not judged: the old sources, for the cause.
mkdir -p "$out"
: >"$out/off.txt"
# One sample on both games: the lines of what each shows that are off.
sample() {
  local case=$1 lines
  mark
  pmark
  cmd markers distance
  pcmd markers distance
  pause 2 # settle: the window the world labels' lines come in, one per label over the frames after the ask (no last line to wait for)
  lines=$(
    since | grep -E 'markers distance: ' | sed "s/^/ours ($case): /"
    psince | grep -E 'markers distance: ' | sed "s/^/partner's ($case): /"
  )
  printf '%s\n' "$lines" >>"$out/samples.txt"
  grep -E '= -?[0-9]+ m shown off|" = -?[0-9]+ m shown, true [0-9.]+ m, .*: off' <<<"$lines" >>"$out/off.txt" || true
  grep -qE 'markers distance: player' <<<"$lines" || note "($case) no distance line"
}
ensure host
partner_join
read -r x y z yaw <<<"$(spot test-field)"
# Standing, 7 m apart.
pat "$(awk -v x="$x" 'BEGIN { print x + 7 }') $y $z $yaw"
pause 2 # settle: our copy of the partner done with its teleport before the standing samples (no line says so)
for _ in 1 2 3; do sample standing; done
# Walking, then sprinting (the partner's pad, in the background).
pgame pilot run tools/pilot/routines/walk-sprint.pilot >"$out/pilot-walk.log" 2>&1 &
walker=$!
for _ in 1 2 3 4 5 6; do
  sample walking
  pause 1 # settle: paces the samples along the walk
done
wait "$walker" || note "the partner's walk: $(tail -1 "$out/pilot-walk.log")"
# Right after a teleport, by either.
pat "$(awk -v x="$x" 'BEGIN { print x + 7 }') $y $z $yaw"
sample "after the partner's teleport"
at "$(awk -v x="$x" 'BEGIN { print x - 25 }') $y $z $yaw"
sample "after our teleport"
at test-field
# One V high above the other: the partner 40 m up (it falls: one sample).
pcmd teleport "$(awk -v x="$x" 'BEGIN { print x + 7 }') $y $(awk -v z="$z" 'BEGIN { print z + 40 }') $yaw"
sleep 0.5 # settle: half a second into the fall, the sample taken while it falls
sample "the partner 40 m up"
pause 5 # settle: the partner lands from its 40 m fall before its next teleport (no line says it landed)
# Beyond the puppet's range: the partner 600 m off.
pat "$(awk -v x="$x" 'BEGIN { print x + 600 }') $y $z $yaw" lower
pause 3 # settle: our game takes in the partner 600 m off (its puppet gone, the mappin only) before the samples (no line says so)
for _ in 1 2; do sample "600 m apart"; done
pat "$(awk -v x="$x" 'BEGIN { print x + 7 }') $y $z $yaw"
pause 3 # settle: our game takes in the partner back 7 m off (its puppet again) before the next case (no line says so)
# The partner in another world: as its entry says, where its body was left.
pcmd elsewhere test cyberspace
expect 'elsewhere: player [0-9]+ is in cyberspace' 13
sample "the partner in cyberspace"
pcmd elsewhere test off
expect_partner 'elsewhere: our V is back from cyberspace' 12
# Driving fast: the partner at the wheel of its own car, AutoDrive.
if pgame pilot run tools/pilot/routines/mount-car.pilot >"$out/pilot-mount.log" 2>&1; then
  pgame pilot run tools/pilot/routines/autodrive.pilot >"$out/pilot-drive.log" 2>&1 &
  driver=$!
  for _ in 1 2 3 4 5 6; do
    sample "the partner driving"
    pause 1 # settle: paces the samples along the drive
  done
  wait "$driver" || note "the partner's drive: $(tail -1 "$out/pilot-drive.log")"
  # As a passenger: our V in the partner's car, the partner driving.
  cmd vehicle ride
  expect 'vehicle ride: in player [0-9]+' 10
  pgame pilot run tools/pilot/routines/autodrive.pilot >"$out/pilot-drive2.log" 2>&1 &
  driver=$!
  for _ in 1 2 3 4; do
    sample "our V a passenger"
    pause 1 # settle: paces the samples along the ride
  done
  wait "$driver" || true
  cmd vehicle unride
else
  note "driving skipped: the partner did not take its car ($(tail -1 "$out/pilot-mount.log"))"
fi
note "samples: $(grep -c 'markers distance: player' "$out/samples.txt" || true); off: $(grep -c '' "$out/off.txt" || true) (puppet off $(grep -c 'puppet off' "$out/samples.txt" || true), mappin off $(grep -c 'mappin off' "$out/samples.txt" || true): the old sources)"
if [ -s "$out/off.txt" ]; then
  fail "a shown distance off by more than max(5 m, 5 %): $(head -1 "$out/off.txt" | cut -c1-220)"
fi
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
