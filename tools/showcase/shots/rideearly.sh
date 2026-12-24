# local measure (not for the branch): ride-early off and on in turns, Nova driving, Rook riding, camera and ride watches on both
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
# shellcheck source=/dev/null
source tools/showcase/shots/chain.sh
seg=${RE_SEG:-20}
seq=${RE_SEQ:-off on off on}
n=$(wc -w <<<"$seq")
showcase_session
at "${PLACE:-kabuki-east-road}"
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
chain_start "before the partner rides"
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 10
pause 3
cmd vehicle camera fpp
pcmd vehicle camera "${RE_PCAM:-fpp}"
if [ -n "${RE_PRE:-}" ]; then
  while IFS= read -r c <&3; do
    [ -n "$c" ] || continue
    case "$c" in p:*) pcmd "${c#p:}" </dev/null ;; o:*) cmd "${c#o:}" </dev/null ;; *)
      pcmd "$c" </dev/null
      cmd "$c" </dev/null
      ;;
    esac
  done 3<"$RE_PRE"
  pause 1
  note "pre switches (partner log): $(psince | grep -oE 'vehicle (ride (early|velocity|hold)|smooth): [a-z]+(, [a-z ]+)?' | tail -4 | tr '\n' ';')"
fi
cmd vehicle camera watch on
pcmd vehicle camera watch on
total=$((n * (seg + 8) + 15))
if [ "${RE_DRIVE:-auto}" = rough ]; then
  # fixed inputs from the start, no AutoDrive (the coordinator, 2026-12-23): 12 s a round, rounds to cover the take, the limit past them
  rounds=$((total / 12 + 2))
  drive=$(
    pilot_file drive <<P
limit $((rounds * 12 + 40))
needs veh == 1
trigger rt 1 3
repeat $rounds
  trigger rt 1 2.5
  trigger lt 1 1.2
  trigger rt 1 1.5
  stick left -1 0 1
  trigger rt 1 2
  stick left 1 0 0.8
  trigger rt 1 2
  trigger lt 1 1
end
P
  )
else
  drive=$(
    pilot_file drive <<P
limit $((total + 30))
needs veh == 1
trigger lt 1 1.5
wait 1
act autodrive on
until auto == 1 timeout 5
wait $total
optional act autodrive off
P
  )
fi
pilot_bg ours "$drive"
driver=$!
pause 6
if grep -q FAIL "$out/pilot-drive.log"; then
  query pos position
  fail "the drive failed, our V in its car at $pos: $(grep FAIL "$out/pilot-drive.log" | tail -1)"
fi
i=0
clipped=''
for mode in $seq; do
  i=$((i + 1))
  pmark
  # the early move is on by itself; the command "on" caused the one-frame stops (the coordinator, 2026-12-23): sent only to turn it off
  if [ "$mode" != on ]; then
    pcmd vehicle ride early "$mode"
    expect_partner "vehicle ride early: $mode, done" 5
  fi
  cmd vehicle ride watch
  pcmd vehicle ride watch
  note "segment $i early $mode: start $(date +%T.%3N)"
  if [ -n "${RE_CLIP:-}" ] && [[ " $clipped " != *" $mode "* ]]; then
    clipped="$clipped $mode"
    pause 3
    name_save=$name
    name="$name-early$mode"
    rec_start partner
    pause 10
    rec_stop
    name=$name_save
    pause $((seg > 13 ? seg - 13 : 1))
  else
    pause "$seg"
  fi
  note "segment $i early $mode: end $(date +%T.%3N)"
  cmd vehicle ride watch
  pcmd vehicle ride watch
  pcmd vehicle ride early
  pcmd vehicle camera watch
  cmd vehicle camera watch
done
wait "$driver" || note "the drive: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -1)"
pcmd vehicle moves
if [ -n "${RE_ENTRY:-}" ]; then
  # out and in again with the early move on, the car standing
  pcmd vehicle unride
  expect_partner 'player [0-9]+: on foot|vehicle ride: out' 30
  pause 3
  pcmd vehicle ride
  expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 10
  pause 3
  shot early-entry
  note "entry: done"
fi
if [ "${RE_END:-}" = leave ]; then
  # the car deleted while ridden: our game leaves, the partner's copy goes with Rook in it
  pmark
  cmd coop leave
  pause 8
  pquery pworld world
  note "after the ridden car went: partner world $pworld"
  note "partner lines: $(psince | grep -E 'ride frame|ride early|session ended|copy|seat|vehicle' | tail -8 | cut -c30-220 | tr '\n' '|')"
fi
[ "${RE_END:-}" = leave ] || everybody_out
chain_stop "everybody out"
reject_partner 'watchdog: game thread silent'
reject 'watchdog: game thread silent'
