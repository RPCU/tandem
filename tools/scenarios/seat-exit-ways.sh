# DIAGNOSTIC (not for a sweep): who puts a partner back in the car they got out of: three ways out of the seat, rounds of each in one game, counted
# shellcheck shell=bash disable=SC2317,SC2154
# 1: nothing of its mind cleared (c18dff885); 2: its mount request cleared,
# in its declared type; 3: that and its mind off for 3 s. WAYS, WAY_ROUNDS.
ensure host
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
rounds=${WAY_ROUNDS:-5}
table=''
bad1=0 bad2=0 bad3=0
for round in $(seq "$rounds"); do
  for way in ${WAYS:-1 2 3}; do
    mark
    cmd vehicle exit "$way"
    expect "vehicle exit: way $way" 5
    peer join "$address" --mode drive --body female --drive-seconds 8
    expect 'joined \(player [0-9]+' 20
    pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
    expect "player $pid: seated in seat_front_left of player $pid.s car" 40
    start=$SECONDS
    until since | has -E "player $pid: on foot[[:space:]]*\$"; do
      ((SECONDS - start < 30)) || fail "the mock player did not get out of its car within 30 s"
      remote "cd '$dir'; f=red4ext/plugins/tandem/tandem.cmd; for i in \$(seq 1 30); do [ -e \"\$f\" ] || { echo 'vehicle reseat' > \"\$f.new\" && mv -f \"\$f.new\" \"\$f\"; }; sleep 0.05; done"
      synced
    done
    pause 5 # settle: time-based: 18 of its mounts fit
    synced
    after=$(since | sed -n "/player $pid: on foot[[:space:]]*\$/,\$p")
    n=$(grep -cE "player $pid: still in [^ ]+ of [a-z ]*car by the engine" <<<"$after" || true)
    off=$(grep -cE "player $pid: its body.s own mind wanted back in the car: that request taken off" <<<"$after" || true)
    [ "$n" -le 1 ] || case $way in 1) bad1=$((bad1 + 1)) ;; 2) bad2=$((bad2 + 1)) ;; 3) bad3=$((bad3 + 1)) ;; esac
    note "round $round way $way: back in the car $n time(s) in 5 s, $off request(s) taken off after the exit"
    table+="$way:$n "
    pkill -x tandem-peer || true
    expect "player $pid left" 30
    cmd vehicle clear
    expect 'vehicle clear: done' 10
  done
done
cmd vehicle exit 0
note "ways, back in the car: $table"
note "put back, of $rounds rounds each: way 1: $bad1, way 2: $bad2, way 3: $bad3"
happened "$bad1" "exits put back with nothing cleared"
[ "$bad1" -gt 0 ] || fail "not decided: way 1 never showed the fault in $rounds rounds"
reject 'watchdog: game thread silent'
