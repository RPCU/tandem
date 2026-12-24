# local measure (not for the branch): car-track item 4, the driver's stream stopping and starting again: Nova drives, parks, gets out, walks 10 m and back, drives on; parks, sprints about 50 m off, 6 s on foot, calls her car (the same car: no command makes another owned car the active one), takes it and drives off: once with Rook watching from about 15 m, once with Rook getting in after the call; `vehicle ride record 60` on both at each phase, every beat's time noted
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
# shellcheck source=/dev/null
source tools/showcase/shots/chain.sh
showcase_session
at "${PLACE:-kabuki-east-road}"
take_car
cmd vehicle camera fpp
cmd vehicle camera watch on
pcmd vehicle camera watch on
chain_start "before the first drive"
beat() { note "beat $1: $(date +%T.%3N)${2:+ $2}"; }
run_pilot() { # NAME: the routine on stdin, run by our game's pilot, its FAIL noted
  local f
  f=$(pilot_file "$1")
  $game pilot run "$f" >"$out/pilot-$1.log" 2>&1 || note "pilot $1: $(grep -E 'FAIL' "$out/pilot-$1.log" | tail -1)"
}
drive_for() { # TAG SECS: AutoDrive on for SECS, then off and braked to a stop
  run_pilot "drive-$1" <<P
limit $(($2 + 30))
needs veh == 1
trigger lt 1 1.5
wait 1
act autodrive on
until auto == 1 timeout 5
wait $2
act autodrive off
trigger lt 1 2.5
wait 3
P
}
get_out() {
  run_pilot "out-$1" <<P
limit 20
needs veh == 1
act exit
until veh == 0 timeout 12
P
}
walk_to() { # TAG DX DY PACE: on foot, to that offset from where our V stands
  run_pilot "walk-$1" <<P
limit 40
needs veh == 0
calibrate move
walk ~$2 ~$3 pace $4 timeout 25
P
}
get_in() {
  run_pilot "in-$1" <<P
limit 30
needs veh == 0
act mount
until veh == 1 and seat == driver timeout 15
P
}
call_car() {
  run_pilot "call-$1" <<P
limit 60
needs veh == 0
act summon
until car > 0 and car < 20 timeout 45
P
}
watch_from() { # DIST: Rook on foot DIST m from our V, facing her
  local here spot yaw
  query here position
  spot=$(awk -v h="$here" -v d="$1" 'BEGIN { split(h, p, " "); printf "%.2f %.2f %.2f", p[1] + d, p[2], p[3] }')
  yaw=$(yaw_to "$spot" "$here")
  pcmd vehicle unride >/dev/null 2>&1 || true
  pcmd teleport "$spot $yaw"
  pause 4
  pquery pw position
  note "Rook watching from $pw, our V at $here"
}
pos_note() {
  query cp summons ours
  query vp position
  note "$1: our car at $cp, our V at $vp"
}
records() { beat "phase $1 (records chained)"; }

# phase A: drive, park, out, 10 m and back, in, drive on, park (Rook watching from 15 m)
records A
drive_for a1 12
beat parked-a1
pos_note "parked a1"
watch_from 15
name0=$name
name="$name0-a"
rec_start partner
beat "film a start"
pause 3
get_out a
beat out-a
walk_to a10 10 0 walk
beat walked-10
walk_to aback -10 0 walk
beat walked-back
get_in a
beat in-a
pause 3
drive_for a2 8
beat parked-a2
pos_note "parked a2"
rec_stop
name=$name0
beat "film a end"

# phase B: out, about 50 m off on foot, 6 s, the call, Rook watching from 15 m, in, drive off
records B
get_out b
beat out-b
walk_to b50 0 50 sprint
beat ran-50
query vp position
note "our V after the run: $vp"
pause 6
watch_from 15
name0=$name
name="$name0-b"
rec_start partner
beat "film b start"
pause 2
beat call-b
call_car b
beat car-here-b
pos_note "called b"
pause 4
get_in b
beat in-b
pause 3
beat pull-off-b
drive_for b1 10
beat parked-b
pos_note "parked b"
rec_stop
name=$name0
beat "film b end"

# phase C: out, about 50 m off, 6 s, the call, Rook gets in as passenger after it, drive off
records C
get_out c
beat out-c
walk_to c50 0 -50 sprint
beat ran-50c
pause 6
watch_from 6
beat call-c
call_car c
beat car-here-c
pos_note "called c"
pause 3
pmark
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 15
beat rook-in-c
pcmd vehicle camera fpp
get_in c
beat in-c
name0=$name
name="$name0-c"
rec_start partner
beat "film c start"
pause 3
beat pull-off-c
drive_for c1 12
beat parked-c
pos_note "parked c"
rec_stop
name=$name0
beat "film c end"
get_out end
beat out-end
pcmd vehicle unride >/dev/null 2>&1 || true
pause 4
beat partner-out-end
chain_stop "everybody out"
pcmd vehicle camera watch
cmd vehicle camera watch
pcmd vehicle moves
reject_partner 'watchdog: game thread silent'
reject 'watchdog: game thread silent'
