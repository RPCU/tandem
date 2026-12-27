# A car stands across a pavement people walk along: how many walk through it, in the game alone and as a session's host (numbers for a comparison)
# shellcheck shell=bash disable=SC2317,SC2154
# pair-traffic-drivers, 2026-12-26 17:33: a woman walked through the car our V
# sat in, on the host's own game and on its partner's: the game's own way with
# a car in a pedestrian's path, or ours? The same car on the same spot, each
# from the save's own hour: alone (tandem idle, no session), then hosting with
# a player beside.
# To look at: crowd-car-alone, crowd-car-host: the people at the car.
# stands: six street walkers did, on the ground, in the partners' logs of 2026-12-26 and 27
CROWD_AT=${CROWD_AT:--1006.5 1859.2 39.7 90}
CROWD_S=${CROWD_S:-80}
# watched NAME: our V on the walkers' way (they go east and west there), the
# car 2.5 m before it, facing north: across it; then a look a second.
watched() {
  local name=$1 looks=0 in=0 near=0 line n
  at "$CROWD_AT"
  cmd vehicle pillion solo Vehicle.v_standard2_archer_hella_player
  expect 'vehicle pillion solo: Vehicle.v_standard2_archer_hella_player spawning \(true\)' 5
  pause 5 # settle: the car on its wheels, the crowd there
  mark
  while ((looks < CROWD_S)); do
    looks=$((looks + 1))
    cmd vehicle inside
    pause 0.7 # measure: a look about every second
  done
  shot "crowd-car-$name"
  synced
  while read -r line; do
    n=$(sed -nE 's/.*vehicle inside: ([0-9]+) in it, ([0-9]+) within 3 m.*/\1 \2/p' <<<"$line")
    [ -n "$n" ] || continue
    [ "${n% *}" = 0 ] || in=$((in + 1))
    [ "${n#* }" = 0 ] || near=$((near + 1))
  done < <(since | grep -F 'vehicle inside: ')
  note "ANSWER $name: in $looks looks somebody was within 3 m of the car in $near, inside it in $in"
  printf '%s %s\n' "$near" "$in" >"$out/$name.txt"
  [ "$near" -gt 0 ] || fail "not staged: nobody came by the car ($name); another CROWD_AT"
}
ensure off
watched alone
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
watched host
read -r _ alone <"$out/alone.txt"
read -r _ host <"$out/host.txt"
note "ANSWER inside the car: alone $alone, hosting $host"
cmd vehicle pillion solo gone
happened 2 'watches of a car across a pavement'
reject 'watchdog: game thread silent'
