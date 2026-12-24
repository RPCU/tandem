# A partner's body built again on foot after a stuck exit ("seat stuck") follows its player: it walks 5 m off its car and back, dressed, led by our controller, never built a second time
# shellcheck shell=bash disable=SC2317,SC2154
# seats (F55): a partner that gets out while the game's own controller has
# its body ("the game's own on its body (type 1)") is frozen on foot; 1.5 s
# later its body is built again (the fallback "seat stuck"). seat-exit-in-wait
# fails on that fallback; this one waits for it (1 round of 17 on d5cbf12e5,
# 2026-12-24), then watches the new body: the mock walks 5 m along +X from
# beside its car and back (--park-walk), our V looking on from 8 m. The
# exit's own "stands on foot, our controller on its body" is not said for a
# body built while on foot.
# To look at (seat-exit-rebuilt-1s, -3s, -5s): the partner dressed, standing
# then walking beside its car, not frozen in a seat's pose.
allow_fallback "seat stuck"
ensure host
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
hit=''
rounds=${ROUNDS:-36}
for round in $(seq "$rounds"); do
  mark
  peer join "$address" --mode drive --body female --drive-seconds 12 --park-walk 3
  expect 'joined \(player [0-9]+' 20
  pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
  expect "player $pid: seated in seat_front_left of player $pid.s car" 40
  start=$SECONDS
  until since | has -E "player $pid: on foot[[:space:]]*\$"; do
    ((SECONDS - start < 30)) || fail "the mock player did not get out of its car within 30 s"
    # (As seat-exit-in-wait: for 1.5 s, every 50 ms, on the game machine.)
    remote "cd '$dir'; f=red4ext/plugins/tandem/tandem.cmd; for i in \$(seq 1 30); do [ -e \"\$f\" ] || { echo 'vehicle reseat' > \"\$f.new\" && mv -f \"\$f.new\" \"\$f\"; }; sleep 0.05; done"
  done
  t0=$SECONDS
  while ((SECONDS - t0 < 4)); do
    synced
    if since | has "player $pid: puppet built again"; then
      hit=$round
      break
    fi
    pause 0.2
  done
  [ -n "$hit" ] && break
  note "round $round: no body built again"
  pkill -x tandem-peer || true
  expect "player $pid left" 30
  cmd vehicle clear
  expect 'vehicle clear: done' 10
done
happened "$((${#hit} > 0 ? 1 : 0))" "bodies built again after an exit ($rounds rounds at most)"
staged
note "round $hit: player $pid's body built again at $(since | grep -m1 "player $pid: puppet built again" | cut -c2-24)"
# Our V 8 m off, looking along +Y at the line the partner walks.
expect "puppet $pid: [0-9]+ frames, body \(" 5
read -r bx by bz < <(since | sed -nE "s/.*puppet $pid: [0-9]+ frames, body \(([-0-9.]+), ([-0-9.]+), ([-0-9.]+)\).*/\1 \2 \3/p" | tail -1)
[ -n "${bz:-}" ] || fail "no position of player $pid's body after it was built again"
cmd teleport "$(awk -v x="$bx" 'BEGIN { print x + 2.5 }')" "$(awk -v y="$by" 'BEGIN { print y - 8 }')" "$bz" 0
pause 1
shot seat-exit-rebuilt-1s
pause 2 # time-based: the stills at 1, 3 and 5 s after the rebuild
shot seat-exit-rebuilt-3s
pause 2 # time-based: the stills at 1, 3 and 5 s after the rebuild
shot seat-exit-rebuilt-5s
pause 6 # time-based: the walk watched to 11 s after the rebuild
synced
after=$(since | sed -n "/player $pid: puppet built again/,\$p")
look=$(grep -m1 -oE "player $pid: their look \([^)]*\)" <<<"$after" || true)
note "after the rebuild: ${look:-no look line}"
[ -n "$look" ] || fail "no look for player $pid's body built again"
walking=$(grep -E "puppet $pid: [0-9]+ frames, body .* m from target, speed [1-9]" <<<"$after" || true)
note "walking: $(sed -E 's/.*(puppet [0-9]+: [0-9]+ frames.*teleports).*/\1/' <<<"$walking" | paste -sd'|')"
[ -n "$walking" ] || fail "player $pid's body did not walk after it was built again (no frames line with a speed)"
far=$(awk '{ for (i = 1; i < NF; i++) if ($(i + 1) == "m" && $(i + 2) == "from") if ($i + 0 >= 0.5) print }' <<<"$walking")
[ -z "$far" ] || fail "player $pid's body was 0.5 m or more from its target while walking: $(head -1 <<<"$far" | cut -c1-200)"
again=$(grep -c "player $pid: puppet built again" <<<"$after" || true)
note "built again: $again time(s); handed over again since: $(grep -cE "player $pid: on foot, not moved by our controller" <<<"$after" || true)"
[ "$again" -eq 1 ] || fail "player $pid's body was built again $again times"
query seat mounted puppet
expect_value "$seat" = none
reject 'watchdog: game thread silent'
