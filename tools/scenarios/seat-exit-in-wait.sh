# A partner gets out of their car in the moment our game has their puppet out of its seat to seat it again: it stands free on foot, its movement controller back, never frozen
# shellcheck shell=bash disable=SC2317,SC2154
# seats: a puppet seated again is out of its seat for 0.2 s (TandemSeats.
# OutToWait). Its player's "on foot" landing in that time left the body with
# no movement controller until its next seat (rc-041d, #1132; mended by
# #1188). Rare by itself: here `vehicle reseat` is asked again and again
# until the mock player gets out (--drive-seconds), and the log says whether
# it was out of its seat then. Not so, the round is played again, ROUNDS (6)
# at most; none hit is no verdict.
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
  until since | has -E "player $pid: on foot[[:space:]]*\$"; do
    ((SECONDS - start < 30)) || fail "the mock player did not get out of its car within 30 s"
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
[ -n "$hit" ] || fail "not decided: in $rounds rounds the mock player never got out while its puppet was out of its seat"
staged
happened 1 "exit while its puppet was out of its seat (round $hit)"
expect "player $pid: on foot again, movement controller back \(true\)" 10
query seat mounted puppet
expect_value "$seat" = none
# Moved by it: the engine's own report of a puppet our controller drives.
mark
expect "puppet $pid: [1-9][0-9]* frames, body .* 0\.[0-9]+ m from target" 15
shot seat-exit-in-wait
reject 'watchdog: game thread silent'
