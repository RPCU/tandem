# Two games, real traffic: each shared car shows the same number of people seated in it on both games (its owner's and the other's copy), drivers included
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# Real cars only (the test field has parked ones alone: kabuki-market's
# street). SEATED_AT names another spot.
ensure host
partner_join
at "${SEATED_AT:-kabuki-market}"
pat "$(spot "${SEATED_AT:-kabuki-market}" | awk '{ print $1 + 3, $2, $3, $4 }')"
# The street fills and is shared (cars within 100 m, their riders with them).
pause 20 # settle: the street fills and is shared (no line says it is full)
rows() { grep -oE 'street list: [0-9]+ (ours|proxy) .* seats [0-9]+' | sed -E 's/street list: ([0-9]+) (ours|proxy) .* seats ([0-9]+)/\1 \2 \3/'; }
matched=0 differ=0 riders=0 same=" " both=" "
for _ in 1 2 3; do
  mark
  pmark
  cmd street list
  pcmd street list
  pause 3 # settle: a loop: both lists logged (a line per car, no last line) before they are read
  ours=$(since | rows)
  theirs=$(psince | rows)
  while read -r id kind n; do
    [ "$kind" = ours ] || continue
    other=$(awk -v id="$id" '$1 == id && $2 == "proxy" { print $3; exit }' <<<"$theirs")
    [ -n "$other" ] || continue
    both+="$id "
    [ "$n" -gt 0 ] && riders=$((riders + 1))
    if [ "$n" = "$other" ]; then
      same+="$id "
    fi
  done <<<"$ours"
  # The partner's own cars, as we show them.
  while read -r id kind n; do
    [ "$kind" = ours ] || continue
    other=$(awk -v id="$id" '$1 == id && $2 == "proxy" { print $3; exit }' <<<"$ours")
    [ -n "$other" ] || continue
    both+="$id "
    [ "$n" -gt 0 ] && riders=$((riders + 1))
    if [ "$n" = "$other" ]; then
      same+="$id "
    fi
  done <<<"$theirs"
  pause 5 # settle: a loop: paces the three samples apart
done
# A car seen once with the same riders on both is the same (people get in
# and out between two lists taken a moment apart).
ids=$(tr ' ' '\n' <<<"$both" | sed '/^$/d' | sort -u)
for id in $ids; do
  if [[ $same == *" $id "* ]]; then matched=$((matched + 1)); else differ=$((differ + 1)); fi
done
note "seated: $matched cars with the same riders on both games, $differ never the same; $riders car sightings with someone in them"
[ "$riders" -gt 0 ] || fail "no car with anyone in it: no traffic here (SEATED_AT)"
[ "$differ" -eq 0 ] || fail "$differ car(s) never showed the same riders on both games"
shotpair proof-seated
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
