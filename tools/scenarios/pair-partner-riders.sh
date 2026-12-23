# Two games, the partner 78 m from our V on a street with traffic, put beside a car of ours with riders when none comes by: each of our cars near the partner shows the same riders on both games, drivers included
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# A crowd car's riders exist only near its game's camera and V (engine
# traffic-police.md §13.217, §13.221): a car of ours near the partner had
# nobody at its wheel on either game. The host now appends the partner's
# place to the population system's forced places and asks its cars within
# 20 m of the partner for their riders (traffic.md, "Occupants"). Compared:
# each car the host runs within 20 m of the partner's V and within 90 m of
# the host's (its NPCs are shared within 100 m of its V, regions::kShare).
# RIDERS_AT: our V's spot; RIDERS_PARTNER: the partner's, 70 to 90 m off on
# a street with traffic (fixtures or "X Y Z [YAW]"; default kabuki-market
# and kabuki-east-road, 78 m apart: kabuki-market's spot 80 m east, at its
# height, was under the pavement there: the partner fell through, 2026-12-06).
ensure host
partner_join
at "${RIDERS_AT:-kabuki-market}"
pat "${RIDERS_PARTNER:-kabuki-east-road}"
pmark
street_from=$pmark_line
pause 25 # settle: the street fills around both Vs and is shared (no line says it is full)
# "id ours|proxy seats metres-from-this-game's-V", a line per car.
# shellcheck disable=SC2016 # awk's own fields
rows() {
  local program
  program='{ sub(/\r$/, "") } match($0, /street list: our V at /) { split(substr($0, RSTART + RLENGTH), v, " "); next }'
  program+=' match($0, /street list: [0-9]+ (ours|proxy) .* seats [0-9]+/) { k = split(substr($0, RSTART + 13), w, " ");'
  program+=' for (i = 3; i < k; i++) if (w[i] == "at") { x = w[i + 1]; y = w[i + 2]; z = w[i + 3]; break }'
  program+=' for (i = 3; i < k; i++) if (w[i] == "seats") { n = w[i + 1]; break }'
  program+=' printf "%s %s %s %d\n", w[1], w[2], n, sqrt((x - v[1]) ^ 2 + (y - v[2]) ^ 2 + (z - v[3]) ^ 2) }'
  awk "$program"
}
# "id seats metres x y z yaw speed", a line per car of this game's own
# with riders (metres: from this game's V, flat), from a street list.
# shellcheck disable=SC2016 # awk's own fields
riders_cars() {
  local program
  program='{ sub(/\r$/, "") } match($0, /street list: our V at /) { split(substr($0, RSTART + RLENGTH), v, " "); next }'
  program+=' match($0, /street list: [0-9]+ ours .* seats [0-9]+/) { k = split(substr($0, RSTART + 13), w, " "); n = 0; vx = 0; vy = 0;'
  program+=' for (i = 3; i < k; i++) { if (w[i] == "at") { x = w[i + 1]; y = w[i + 2]; z = w[i + 3] }'
  program+=' if (w[i] == "yaw") yaw = w[i + 1]; if (w[i] == "v") { vx = w[i + 1]; vy = w[i + 2] } if (w[i] == "seats") n = w[i + 1] }'
  program+=' if (n > 0) printf "%s %d %d %s %s %s %s %.1f\n", w[1], n, sqrt((x - v[1]) ^ 2 + (y - v[2]) ^ 2), x, y, z, yaw, sqrt(vx ^ 2 + vy ^ 2) }'
  awk "$program"
}
# walked: "x y z" a line, where a shared NPC's body stood on the ground on
# the partner since it came to the street (its puppets' lines, each some 5 s).
walked() {
  pmark_line=$street_from psince | sed -nE 's/.*puppet [0-9]{3,}: [0-9]+ frames, body \((-?[0-9.]+), (-?[0-9.]+), (-?[0-9.]+)\) 0\.[0-2][0-9]* m from target.*, ground,.*/\1 \2 \3/p' | sort -u
}
# riders_spots CARS TRIED OX OY GROUND: where to put the partner beside a
# car of CARS (as riders_cars), "id x y z yaw" a line, best first: a car of
# ours with riders between RIDERS_FAR (40) and 80 m of our V (its NPCs are
# shared to 100 m; the partner's place must be far from our V, where only
# the forced places give a car its riders), not in TRIED; a still one
# (standing at a light, parked) first, the farthest first; the spot one of
# GROUND (walked), 5 to 16 m from the car (for a moving one, from 30 m ahead
# on its lane) and within 1.5 m of its height, the nearest to 10 m first,
# RIDERS_FAR m or more from our V (OX OY), facing the car. (A spot 10 m to
# the car's side, unproven, had no ground: the partner fell under it twice,
# 2026-12-23.)
# shellcheck disable=SC2016 # awk's own fields
riders_spots() {
  local program
  program='BEGIN { pi = atan2(0, -1) } NR == FNR { if (NF == 3) { gx[++g] = $1; gy[g] = $2; gz[g] = $3 } next }'
  program+=' NF >= 8 && index(tried, " " $1 " ") == 0 && $3 >= far && $3 <= 80 { r = $7 * pi / 180; still = $8 < 1; ahead = still ? 0 : 30;'
  program+=' cx = $4 - sin(r) * ahead; cy = $5 + cos(r) * ahead;'
  program+=' for (j = 1; j <= g; j++) { d = sqrt((gx[j] - cx) ^ 2 + (gy[j] - cy) ^ 2); h = gz[j] - $6;'
  program+=' if (d < 5 || d > 16 || h > 1.5 || h < -1.5 || sqrt((gx[j] - ox) ^ 2 + (gy[j] - oy) ^ 2) < far) continue;'
  program+=' printf "%d %06.1f %05.1f %s %.2f %.2f %.2f %.1f\n", still, $3, (d > 10 ? d - 10 : 10 - d), $1, gx[j], gy[j], gz[j] + 0.1, atan2(gx[j] - cx, cy - gy[j]) * 180 / pi } }'
  awk -v far="${RIDERS_FAR:-40}" -v tried="$2" -v ox="$3" -v oy="$4" "$program" <(echo "$5") <(echo "$1") | sort -k1,1nr -k2,2r -k3,3n | cut -d' ' -f4-
}
# ptry X Y Z YAW: the partner's V put there, 0 once it stands there (within
# 4 m, and 3 m of the height), else 1: no ground there (skipped, not a
# failure).
ptry() {
  local from line status=0 sz
  from=$(psettled_lines)
  pcmd teleport "$1 $2 $3 $4"
  from=$(settled_before partner "$from")
  line=$(await_settled partner "$from" "$1" "$2" "$3" 20 first) || status=$?
  [ "$status" = 0 ] || return 1
  sz=$(awk '{ for (i = 1; i < NF; i++) if ($i == "at") { print $(i + 3); exit } }' <<<"$line")
  awk -v a="${sz:-0}" -v b="$3" 'BEGIN { exit !((a - b) ^ 2 < 9) }'
}
reach=20 share=90
drivers=0 both=" " same=" " seen="" far=0
# Samples each car was compared in: a copy's rider comes a moment after its
# car (a car seen once with its rider not there yet had gone out of reach
# by the next sample, 1/0 once, 2026-12-21): a car counts as differing only
# when compared over 8 s or more (two samples of the old pace) and never
# the same. "id@sample@seconds" per sighting.
sightings=" " counted=" "
# When a sighting of a car last counted in $drivers ("" never).
counted_of() {
  local l='' e
  for e in $counted; do [ "${e%@*}" = "$1" ] && l=${e#*@}; done
  echo "$l"
}
last_of() {
  local l=0 e
  for e in $sightings; do [ "${e%%@*}" = "$1" ] && {
    l=${e#*@}
    l=${l%@*}
  }; done
  echo "$l"
}
span_of() {
  local first='' last=0 e t
  for e in $sightings; do
    [ "${e%%@*}" = "$1" ] || continue
    t=${e##*@}
    [ -n "$first" ] || first=$t
    last=$t
  done
  echo $((last - ${first:-0}))
}
# A passing car is within 20 m of the partner for a few seconds: sampled
# every 3 s (8 s before: one sighting in 80 s, and none, on two sweeps of
# thin traffic, 2026-12-21 and 2026-12-22), for up to 180 s until two
# sightings with riders on both games.
# No car of ours near the partner for RIDERS_IDLE s (15): the partner is
# put beside one of ours with riders (riders_spots), a car not tried yet,
# and sampled as before; again with another until two sightings. (Waiting
# for the traffic failed now and then: 42 samples in 151 s, five cars of
# ours with riders standing still 42 to 81 m from our V, none within 20 m
# of the partner, run 2 of 2026-12-22 22:41.)
begun=$SECONDS i=0 near_at=$SECONDS tried=" " placed=0 candidates=0
while [ $((SECONDS - begun)) -lt "${RIDERS_SECONDS:-180}" ]; do
  i=$((i + 1))
  mark
  pmark
  cmd street list
  pcmd street list
  pause 3 # settle: a loop: both lists logged (a line per car, no last line) before they are read
  ours=$(since | rows)
  theirs=$(psince | rows)
  # Each copy within $reach m of the partner, against the host's car.
  while read -r id kind n metres; do
    [ "$kind" = proxy ] && [ "$metres" -le "$reach" ] || continue
    hit=$(awk -v id="$id" '$1 == id && $2 == "ours" { print $3, $4; exit }' <<<"$ours")
    [ -n "$hit" ] || continue
    owner=${hit% *}
    hostMetres=${hit#* }
    if [ "$hostMetres" -gt "$share" ]; then
      far=$((far + 1))
      continue
    fi
    near_at=$SECONDS
    [[ $both == *" $id "* ]] || both+="$id "
    sightings+="$id@$i@$SECONDS "
    seen+="$id $owner/$n ${hostMetres}m/${metres}m; "
    # A sighting with riders on both counts once per car per 8 s (the old
    # pace's two samples): the bar stays two comparisons that far apart.
    if [ "$owner" -gt 0 ] && [ "$n" -gt 0 ]; then
      at=$(counted_of "$id")
      if [ -z "$at" ] || [ $((SECONDS - at)) -ge 8 ]; then
        drivers=$((drivers + 1))
        counted+="$id@$SECONDS "
      fi
    fi
    [ "$owner" = "$n" ] && same+="$id "
  done <<<"$theirs"
  # Enough after three samples once riders were seen on both games and every car seen near the partner matched
  # (one seen briefly, gone from this sample, is not waited for).
  settled=1
  for id in $both; do
    [[ $same == *" $id "* ]] && continue
    [ "$(span_of "$id")" -lt 8 ] && [ "$(last_of "$id")" -lt "$i" ] && continue
    settled=0
  done
  [ "$i" -ge 3 ] && [ "$drivers" -ge "${RIDERS_MIN:-2}" ] && [ "$settled" = 1 ] && break
  # Nobody near the partner a while: beside a car of ours with riders.
  if [ $((SECONDS - near_at)) -ge "${RIDERS_IDLE:-15}" ]; then
    cars=$(since | riders_cars)
    read -r ox oy _ <<<"$(since | awk '{ sub(/\r$/, "") } match($0, /street list: our V at /) { l = substr($0, RSTART + RLENGTH) } END { print l }')"
    ground=$(walked)
    [ -z "$(riders_spots "$cars" " " "$ox" "$oy" "$ground")" ] || candidates=$((candidates + 1))
    while read -r cid px py pz pyaw; do
      [ -n "$cid" ] || continue
      [[ $tried == *" $cid "* ]] && continue
      if ptry "$px" "$py" "$pz" "$pyaw"; then
        tried+="$cid "
        placed=$((placed + 1))
        note "partner riders: nobody near the partner for ${RIDERS_IDLE:-15} s: put beside car $cid of ours ($px $py $pz)"
        break
      fi
      note "partner riders: no ground beside car $cid at $px $py $pz: skipped"
    done <<<"$(riders_spots "$cars" "$tried" "$ox" "$oy" "$ground")"
    near_at=$SECONDS
  fi
done
matched=0 differ=0 once=0
for id in $(tr ' ' '\n' <<<"$both" | sed '/^$/d' | sort -u); do
  if [[ $same == *" $id "* ]]; then
    matched=$((matched + 1))
  elif [ "$(span_of "$id")" -ge 8 ]; then
    differ=$((differ + 1))
  else
    once=$((once + 1))
  fi
done
note "partner riders: $i samples in $((SECONDS - begun)) s; $matched of our cars near the partner with the same riders on both games, $differ never (compared over 8 s or more), $once seen briefly only and different (left out); $drivers sightings with riders on both (one per car per 8 s); $far past $share m of our V left out"
note "partner riders: each sighting (car, riders here/on the partner, from our V/the partner): $seen"
[ "$candidates" -gt 0 ] || [ $((matched + differ + once)) -gt 0 ] || fail "no car of ours with riders within ${RIDERS_FAR:-40} to 80 m of our V in $((SECONDS - begun)) s, none near the partner either"
[ $((matched + differ + once)) -gt 0 ] || fail "no car of ours within $reach m of the partner, $placed time(s) put beside one (RIDERS_AT)"
[ "$differ" -eq 0 ] || fail "$differ car(s) of ours near the partner never showed the same riders on both games"
[ "$drivers" -ge "${RIDERS_MIN:-2}" ] || fail "only $drivers sighting(s) of a car of ours near the partner with riders (want ${RIDERS_MIN:-2})"
shotpair pair-partner-riders
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
