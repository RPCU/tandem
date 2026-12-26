# Two games, real traffic: each shared car shows the same number of people seated in it on both games (its owner's and the other's copy), drivers included
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# Real cars only (the test field has parked ones alone: kabuki-market's
# street). SEATED_AT names another spot. A car is compared only while it is
# within 90 m of its owner's V: its owner shares its NPCs, riders too,
# within 100 m of its V (regions::kShare; traffic.md, "Occupants"), its
# cars farther (b32: a hearse 142 m away, its driver its owner's alone).
# Riders are the ones in each game's world (`seats N`): a crowd car far
# from its owner's camera keeps its riders mounted but out of the world,
# shown by nobody (`detached N`; engine traffic-police.md §13.217). Nor are
# those past the budget of NPCs a game can show (`waiting N`: the farthest of a
# dense street are on their owner's screen only, npcs.md "The budget"; a driver
# 69 m away, 2026-12-25).
ensure host
partner_join
at "${SEATED_AT:-kabuki-market}"
pat "$(spot "${SEATED_AT:-kabuki-market}" | awk '{ print $1 + 3, $2, $3, $4 }')"
# The street fills and is shared (cars within 100 m, their riders with them).
pause 20 # settle: the street fills and is shared (no line says it is full)
# "id ours|proxy seats metres-from-this-game's-V", a line per car.
# shellcheck disable=SC2016 # awk's own fields
rows() {
  local program
  program='{ sub(/\r$/, "") } match($0, /street list: our V at /) { split(substr($0, RSTART + RLENGTH), v, " "); next }'
  program+=' match($0, /street list: [0-9]+ (ours|proxy) .* seats [0-9]+/) { k = split(substr($0, RSTART + 13), w, " ");'
  program+=' for (i = 3; i < k; i++) if (w[i] == "at") { x = w[i + 1]; y = w[i + 2]; z = w[i + 3]; break }'
  program+=' late = 0; for (i = 3; i < k; i++) { if (w[i] == "waiting") late = w[i + 1]; if (w[i] == "seats") { n = w[i + 1] - late; break } }'
  program+=' printf "%s %s %s %d\n", w[1], w[2], n, sqrt((x - v[1]) ^ 2 + (y - v[2]) ^ 2 + (z - v[3]) ^ 2) }'
  awk "$program"
}
share=90
matched=0 differ=0 once=0 riders=0 same=" " both=" " far=0 seen=""
# Each car the first list's game runs, against its copy on the second's:
# compared while within $share m of its owner's V.
compare_cars() {
  local id kind n metres other
  while read -r id kind n metres; do
    [ "$kind" = ours ] || continue
    other=$(awk -v id="$id" '$1 == id && $2 == "proxy" { print $3; exit }' <<<"$2")
    [ -n "$other" ] || continue
    if [ "$metres" -gt "$share" ]; then
      far=$((far + 1))
      continue
    fi
    both+="$id "
    seen+="$id $n/$other ${metres}m; "
    [ "$n" -gt 0 ] && riders=$((riders + 1))
    if [ "$n" = "$other" ]; then
      same+="$id "
    fi
  done <<<"$1"
}
for _ in 1 2 3; do
  mark
  pmark
  cmd street list
  pcmd street list
  pause 3 # settle: a loop: both lists logged (a line per car, no last line) before they are read
  ours=$(since | rows)
  theirs=$(psince | rows)
  compare_cars "$ours" "$theirs"
  # The partner's own cars, as we show them.
  compare_cars "$theirs" "$ours"
  pause 5 # settle: a loop: paces the three samples apart
done
# A car seen once with the same riders on both is the same (people get in
# and out between two lists taken a moment apart). One seen once only, and not the
# same, says nothing: its rider had sat in it for 0.1 s and was seated on the
# other game 1.3 s on (2026-12-25).
ids=$(tr ' ' '\n' <<<"$both" | sed '/^$/d' | sort -u)
for id in $ids; do
  if [[ $same == *" $id "* ]]; then
    matched=$((matched + 1))
  elif [ "$(tr ' ' '\n' <<<"$both" | grep -cx "$id")" -gt 1 ]; then
    differ=$((differ + 1))
  else
    once=$((once + 1))
  fi
done
note "seated: $matched cars with the same riders on both games, $differ never the same, $once seen once only; $riders car sightings with someone in them; $far past $share m of the owner's V left out"
[ "$differ" -eq 0 ] || note "seated: each sighting (car, riders on the owner's game/the copy, from the owner's V): $seen"
[ "$riders" -gt 0 ] || fail "no car with anyone in it: no traffic here (SEATED_AT)"
[ "$differ" -eq 0 ] || fail "$differ car(s) never showed the same riders on both games"
shotpair proof-seated
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
