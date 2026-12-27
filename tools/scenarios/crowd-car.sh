# A car stands across a pavement people walk along: how many walk through it, in the game alone and as a session's host (numbers for a comparison)
# shellcheck shell=bash disable=SC2317,SC2154
# pair-traffic-drivers, 2026-12-26 17:33: a woman walked through the car our V
# sat in, on the host's own game and on its partner's: the game's own way with
# a car in a pedestrian's path, or ours? The same car on the same spot, each
# from the save's own hour: alone (tandem idle, no session), then hosting with
# a player beside.
# To look at: crowd-car-alone, crowd-car-host: the people at the car.
# (CROWD_AT='X Y Z YAW': our V there, the car 2.5 m before it, facing north.)
CROWD_AT=${CROWD_AT:-$(spot kabuki-market | awk '{ print $1, $2, $3, 90 }')}
CROWD_S=${CROWD_S:-80}
# watched NAME: our V among the market's walkers, the car 2.5 m before it; then
# a look a second.
watched() {
  local name=$1 looks=0 in=0 near=0 line n people walkers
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
  # Who: one body there all the time is no walker; the walkers are the answer.
  people=$(since | grep -F 'vehicle inside: ' | grep -oE '[0-9]+ at -?[0-9.]+ -?[0-9.]+ ' | awk '{ print $1 }' | sort | uniq -c | sort -rn)
  walkers=$(awk -v most="$((looks / 4))" 'NF && $1 <= most { n++ } END { print n + 0 }' <<<"$people")
  note "ANSWER $name: in $looks looks somebody was within 3 m of the car in $near, inside it in $in; $walkers walked through (a body in a quarter of the looks or more is no walker)"
  note "who was inside, in how many looks: $(head -5 <<<"$people" | awk 'NF { printf "%s in %s; ", $2, $1 }')"
  note "$(since | grep -F 'vehicle inside: ' | grep ' at ' | tail -1 | sed 's/.*vehicle inside/last/' | cut -c1-200)"
  printf '%s %s\n' "$near" "$walkers" >"$out/$name.txt"
  [ "$near" -gt 0 ] || fail "not staged: nobody came by the car ($name); another CROWD_AT"
}
ensure off
watched alone
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
watched host
read -r _ through_alone <"$out/alone.txt"
read -r _ through_hosting <"$out/host.txt"
note "ANSWER walked through the car: alone $through_alone, hosting $through_hosting"
cmd vehicle pillion solo gone
happened 2 'watches of a car across a pavement'
reject 'watchdog: game thread silent'
