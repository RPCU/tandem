# A partner gets out of their car in the moment our game has their puppet out of its seat to seat it again: it stands free on foot, its movement controller back, never frozen
# shellcheck shell=bash disable=SC2317,SC2154
# seats: a puppet seated again is out of its seat for 0.2 s (TandemSeats.
# OutToWait). Its player's "on foot" landing in that time left the body with
# no movement controller until its next seat (rc-041d, #1132; mended by
# #1188). Rare by itself: here `vehicle reseat` is asked again and again
# until the mock player gets out (--drive-seconds), and the log says whether
# it was out of its seat then. Not so, the round is played again, ROUNDS (6)
# at most; none hit is no verdict.
# RESEATS=one (seat-exit-one-reseat): asked once a round, some 0.1 s before
# the mock gets out (it does --drive-seconds after its seat is announced,
# to 0.03 s: 2026-12-24), as a player meets it. The many found a mount that
# landed after the exit; one may never leave such a mount behind.
# To look at (seat-exit-in-wait): the partner standing beside the car, not
# in a seat's pose.
ensure host
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
hit=''
rounds=${ROUNDS:-6}
for round in $(seq "$rounds"); do
  mark
  peer join "$address" --mode drive --body female --drive-seconds 12
  expect 'joined \(player [0-9]+' 20
  pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
  expect "player $pid: seated in seat_front_left of player $pid.s car" 40
  start=$SECONDS
  if [ "${RESEATS:-many}" = one ]; then
    # (By the game's own clock, on its machine; another lead each round.)
    announced=$(since | sed -nE "s/^\[([^]]+)\].* player $pid: seat 0x[1-9a-f][0-9a-f]* in vehicle .*/\1/p" | tail -1)
    [ -n "$announced" ] || fail "no line says when the mock player's seat was announced"
    lead=$(awk -v r="$round" 'BEGIN { print 0.06 + 0.03 * r }')
    remote "cd '$dir'; f=red4ext/plugins/tandem/tandem.cmd; s=\$(awk -v a=\"\$(date -d '$announced' +%s.%N)\" -v n=\"\$(date +%s.%N)\" 'BEGIN { d = a + 12 - $lead - n; print (d > 12 ? \"far\" : d < 0 ? 0 : d) }'); \
      [ \"\$s\" != far ] || exit 1; sleep \"\$s\"; echo 'vehicle reseat' > \"\$f.new\" && mv -f \"\$f.new\" \"\$f\"" || fail "the one reseat could not be asked (or the log and its machine tell another time)"
  fi
  until since | has -E "player $pid: on foot[[:space:]]*\$"; do
    ((SECONDS - start < 30)) || fail "the mock player did not get out of its car within 30 s"
    if [ "${RESEATS:-many}" = one ]; then
      pause 0.5
      continue
    fi
    # (For 1.5 s, every 50 ms, on the game machine: a command each from here
    # left it seated most of the time.)
    remote "cd '$dir'; f=red4ext/plugins/tandem/tandem.cmd; for i in \$(seq 1 30); do [ -e \"\$f\" ] || { echo 'vehicle reseat' > \"\$f.new\" && mv -f \"\$f.new\" \"\$f\"; }; sleep 0.05; done"
  done
  synced
  # What its puppet's seat was as its player got out: the last word on it.
  was=$(since | awk -v p="player $pid: " '
    index($0, p "seated in ") { seat = "in" }
    index($0, "vehicle reseat: player ") { seat = "out" }
    index($0, p "on foot") && !index($0, "on foot again") { print seat; exit }')
  note "round $round: its puppet was ${was:-?} of its seat as player $pid got out"
  if [ "$was" = out ]; then
    hit=$round
    break
  fi
  pkill -x tandem-peer || true
  expect "player $pid left" 30
  cmd vehicle clear
  expect 'vehicle clear: done' 10
done
happened "$((${#hit} > 0 ? 1 : 0))" "exits while its puppet was out of its seat (in $rounds rounds at most)"
staged
# (Said 2.5 s after it stood up with our controller on its body all the while
# at the end; "movement controller back" said true of partners that stood
# frozen, 5 of 15, 2026-12-24.)
expect "player $pid: stands on foot, our controller on its body" 15
query seat mounted puppet
expect_value "$seat" = none
# (#1263: a body the engine seated or left against its player's word is set
# right each tick, and says so.)
note "set right after the exit: $(since | grep -cE "player $pid: still in [^ ]+ of the car by the engine, not by their word: taken out" || true) time(s) taken out, $(since | grep -c "player $pid: not in its seat .* asked for anew" || true) seated anew"
# It stays out: on round-2 the body was back in the seat every 0.27 s, for as
# long as its player stayed, after this very line (8 exits of 11, 4 of them
# counted as passed, 2026-12-24). One mount may land late; at the second its
# body is built again (a fallback, which fails this by itself).
pause 6 # settle: time-based: 20 of those in it
synced
after=$(since | sed -n "/player $pid: on foot[[:space:]]*\$/,\$p")
back=$(grep -cE "player $pid: still in [^ ]+ of [a-z ]*car by the engine" <<<"$after" || true)
note "its own mind: $(grep -cE "player $pid: its body.s own mind wanted back in the car: that request taken off" <<<"$after" || true) request(s) taken off, $(grep -cE "player $pid: its body.s own mind .* stays" <<<"$after" || true) that stayed; built again: $(grep -cE "player $pid: puppet built again" <<<"$after" || true)"
note "back in the car after the exit: $back time(s); our controller handed over again: $(grep -cE "player $pid: on foot, not moved by our controller.*: handed over again" <<<"$after" || true) time(s)"
[ "$back" -le 2 ] || fail "its body was back in the car $back times in the 6 s after its player got out"
query later mounted puppet
expect_value "$later" = none
# Moved by it: the engine's own report of a puppet our controller drives.
mark
expect "puppet $pid: [1-9][0-9]+ frames, body .* 0\.[0-9]+ m from target" 15
shot seat-exit-in-wait
reject 'watchdog: game thread silent'
