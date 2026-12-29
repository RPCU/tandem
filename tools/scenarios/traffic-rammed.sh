# As host: a guest's car rams our driven street cars on its screen: each is pushed out of its lane here, and drives on again
# shellcheck shell=bash disable=SC2317,SC2154
# traffic.md, "A ram" (TandemTraffic.Shoves, ShovedAgain): before, only the
# driver honked. The mock guest rams one every 6 s (--ram-driven), its own car
# far from it, so our game feels nothing itself.
# To look at: traffic-rammed: a car knocked off its line, then on its way.
ensure host
at "${TRAFFIC_AT:--915 1850 36.2 180}"
pause 5 # settle: the street's traffic comes round our V before the guest joins
mark
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --ram-traffic 6 --ram-driven
expect 'joined \(player [0-9]+' 20
expect_peer 'street: rammed vehicle' 40
expect "street: vehicle [0-9]+ of ours pushed by a partner's car" 10
shot traffic-rammed
expect "street: vehicle [0-9]+ of ours pushed by a partner's car, out of its lane" 40
expect 'street: vehicle [0-9]+ back into the traffic after the push' 30
car=$(since | grep -oE 'vehicle [0-9]+ back into the traffic' | head -1 | awk '{ print $2 }')
# It drives on: 5 m or more within 6 s (by its places: its velocity may read 0
# in the traffic's hands), or out of every V's reach by then (it was, 4 s
# later, 2026-12-27). Standing all that time fails; not while it waits, the way
# ahead of it taken, or is pushed again (the mock rams on: a car let go at
# 17:45:24 waited, was pushed twice more, and drove off at :34, 2026-12-28).
held() { # 1: it waits for its lane, or was pushed and is not let back yet
  awk -v c="vehicle $car " 'index($0, c) {
    if (/of ours pushed by/) { pushed = 1; waits = 0 }
    if (/back into the traffic/) pushed = 0
    if (/waits: the way ahead/) waits = 1
    if (/joins its lane/) waits = 0
  } END { print (pushed || waits) ? 1 : 0 }'
}
let_go=$SECONDS
goes='' first='' gone=0 seconds=0
while [ "$seconds" -lt 6 ] && [ "$SECONDS" -lt $((let_go + 45)) ]; do
  if [ "$(since | held)" = 1 ]; then
    first=''
  else
    seconds=$((seconds + 1))
  fi
  cmd street list
  synced
  place=$(since | grep -oE "street list: $car ours .*" | tail -1 | sed -nE 's/.* at (-?[0-9.]+) (-?[0-9.]+) .*/\1 \2/p')
  first=${first:-$place}
  if [ -n "$place" ]; then gone=$(awk -v a="$first" -v b="$place" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.1f", sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }'); fi
  if awk -v m="$gone" 'BEGIN { exit !(m >= 5) }'; then goes="$gone m on"; fi
  if [ "$(since | grep -cE "vehicle $car .*no longer shared: out of every V's reach" || true)" != 0 ]; then goes="out of every V's reach"; fi
  if [ -n "$goes" ]; then break; fi
  pause 1 # measure: its way in a second
done
[ -n "$goes" ] || fail "vehicle $car stands 6 s after it was let back into the traffic ($gone m on)"
note "vehicle $car drives on: $goes"
jumps=$(since | grep -oE 'vehicle [0-9]+ was put [0-9.]+ m on by our traffic' | awk '{ n[$2]++ } END { for (i in n) if (n[i] > m) m = n[i]; print m + 0 }')
note "told gliding: at most $jumps time(s) for one car"
expect_value "$jumps" '<=' 3
happened "$(since | grep -c "of ours pushed by a partner's car")" 'street cars of ours pushed'
reject 'watchdog: game thread silent'
