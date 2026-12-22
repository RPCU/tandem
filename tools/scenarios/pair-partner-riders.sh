# Two games, the partner 78 m from our V on a street with traffic: each of our cars near the partner shows the same riders on both games, drivers included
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
# thin traffic, 2026-12-21 and 2026-12-22), for up to 150 s until two
# sightings with riders on both games.
begun=$SECONDS i=0
while [ $((SECONDS - begun)) -lt "${RIDERS_SECONDS:-150}" ]; do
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
[ $((matched + differ + once)) -gt 0 ] || fail "no car of ours within $reach m of the partner (RIDERS_AT, RIDERS_DX)"
[ "$differ" -eq 0 ] || fail "$differ car(s) of ours near the partner never showed the same riders on both games"
[ "$drivers" -ge "${RIDERS_MIN:-2}" ] || fail "only $drivers sighting(s) of a car of ours near the partner with riders (want ${RIDERS_MIN:-2})"
shotpair pair-partner-riders
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
