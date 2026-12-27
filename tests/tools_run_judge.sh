#!/usr/bin/env bash
# tools/run-judge.py on logs of a few lines, each fault in the words the games
# said it on 2026-12-26, and what must stay quiet.
set -euo pipefail
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
at() { echo "[2026-01-01 00:$1.000] [info    ] [   320] [tandem] $2"; }
want() { # NAME STATUS LINE [PARTNER]: our log on standard input
  local got status=0
  got=$(tools/run-judge.py - "${@:4}" <"$dir/ours" 2>&1) || status=$?
  if [ "$status" != "$2" ] || ! grep -qE -- "$3" <<<"$got"; then
    echo "tools_run_judge: $1: status $status (want $2), no '$3' in:"
    echo "$got"
    exit 1
  fi
}
judge() { cat >"$dir/ours" && want "$@"; }

# A partner's body: ours again at 01:00, lost while its V lies down, the V up at 02:00.
lost() {
  at 01:00 'puppet 1: controller attached'
  at 01:00 "[script] player 1: its body kept by our controller"
  at 01:50 'player 1: life 2 (flags 0x0)'
  at 01:55 'puppet 1: controller detached'
  at 02:00 'player 1: life 0 (flags 0x0)'
}
{ lost && at 02:28 'player 1: life 1 (flags 0x0)'; } | judge 'a partner frozen on foot' 1 "^FAIL ours: body: 1 time\(s\) .*player 1 00:02:00 for 28 s"
{ lost && at 02:04 'puppet 1: controller attached' && at 02:28 x; } | judge 'brought back' 0 '^ok   ours: body: 1 '
{ lost && at 02:01 "[script] player 1: seated in seat_front_left of player 1's car" && at 02:28 x; } | judge 'in a seat' 0 '^ok   ours: body: '
{ lost && at 02:01 'player 1: busy 9 (flags 0x0, workspot 0x0 entry 2, device 0x2)' && at 02:28 x; } | judge 'busy at a device' 0 '^ok   ours: body: '
{ lost && at 02:01 "[script] player 1: its body free for the game's controllers" && at 02:28 x; } | judge 'let go on purpose' 0 '^ok   ours: body: '
{ lost && at 02:01 'player 1: left' && at 02:28 x; } | judge 'gone' 0 '^ok   ours: body: '

at 01:00 'our V behind a loading screen for the others' >"$dir/ours"
at 01:49 'command: x' >>"$dir/ours"
want 'a loading screen without an end' 1 '^FAIL ours: loading: .* for 49 s from 00:01:00 on'
{ at 01:00 'our V behind a loading screen for the others' && at 01:13 'our V out of its loading screen for the others' && at 02:49 x; } | judge 'an ordinary one' 0 '^ok   ours: loading: 1 .* longest 13 s'

# Ten riders told, their bodies here, seated each at its delay.
riders() { # DELAY...
  local i=0
  : >"$dir/theirs"
  for delay in "$@"; do
    i=$((i + 1))
    at 01:00 "[script] npcs: $i sits in seat_front_left of shared vehicle 1677$i"
    at 01:01 "[script] levels: proxy $i rarity 9 -> 6 (its owner's)" >>"$dir/theirs"
    at "01:$((1 + delay))" "[script] npcs: proxy $i seated in seat_front_left of player 5's vehicle" >>"$dir/theirs"
  done
  at 02:00 x >>"$dir/theirs"
}
riders 10 11 12 13 14 15 16 17 18 19 | judge 'riders slower than they come' 1 '^FAIL partner: riders: 10 of 10 ' "$dir/theirs"
riders 10 10 10 10 11 11 11 12 12 12 | sed 's/x/x/' >"$dir/ours"
sed -i 's/01:1[0-9]\.000/01:03.000/' "$dir/theirs"
want 'riders seated in time' 0 '^ok   partner: riders: 0 of 10 ' "$dir/theirs"

# Ten riders as slow, their cars there as WHAT says.
cars() { # WHAT
  riders 10 11 12 13 14 15 16 17 18 19 >"$dir/ours"
  local i
  {
    for i in 1 2 3 4 5 6 7 8 9 10; do
      at 01:00 "[script] street: vehicle 1677$i Vehicle.x of player 1 (flags 33) spawning at (1, 2, 3)"
      case $1 in
      come) at 01:02 "[script] street: vehicle 1677$i's body is here" ;;
      late) at "01:$((9 + i))" "[script] street: vehicle 1677$i's body is here" ;;
      older) at "01:$(printf %02d $((8 + i)))" "[script] street: check: vehicle 1677$i's body asked for (put off before)" ;;
      esac
    done
    [ "$1" != never ] || at 01:02 "[script] street: vehicle 9's body is here"
    cat "$dir/theirs"
  } | sort -s -k2,2 >"$dir/cars"
  mv "$dir/cars" "$dir/theirs"
}
cars come && want 'their cars there with nobody in them' 1 '^FAIL partner: riders: 10 of 10 ' "$dir/theirs"
cars late && want 'their cars came as late as they sat' 0 '^ok   partner: riders: 0 of 10 ' "$dir/theirs"
cars older && want 'the same, a log without the line' 0 '^ok   partner: riders: 0 of 10 ' "$dir/theirs"
cars never && want 'their cars never there' 2 '^--   partner: riders: nobody ' "$dir/theirs"
# Never seated: themselves gone 3 s after their cars came, or their cars.
left() { # LINE, # its rider
  cars come
  sed -i '/ seated in /d' "$dir/theirs"
  for i in 1 2 3 4 5 6 7 8 9 10; do at 01:05 "${1//#/$i}" >>"$dir/theirs"; done
  sort -s -k2,2 -o "$dir/theirs" "$dir/theirs"
}
left '[script] npcs: proxy # gone, not seen in a seat'
want 'riders who left' 0 '^ok   partner: riders: 0 of 10 .*10 never' "$dir/theirs"
left '[script] street: vehicle 1677# Vehicle.x no longer shared: out of every V.s reach'
want 'their cars left' 0 '^ok   partner: riders: 0 of 10 .*10 never' "$dir/theirs"
left x
want 'neither, and never seated' 1 '^FAIL partner: riders: 10 of 10 .*10 never' "$dir/theirs"

# Six lists 2 s apart, two cars driving by, with SEATS each.
street() { # KIND SEATS
  local t
  for t in 10 12 14 16 18 20; do
    at "01:$t" '[script] street list: our V at 0 0 0'
    for car in 1 2; do
      at "01:$t" "[script] street list: $car $1 Vehicle.x default at $((t - 10)) $((car * 9)) 0 yaw 0 flags 0 off -1 v 0 0 lamps 0 wreck 0 detached 0 waiting 0 seats $2 dents 0 parts 0"
    done
    at "01:$t" '[script] street list: 2 vehicle(s), 2 with a body'
  done
}
street ours 1 >"$dir/theirs"
street proxy 0 | judge 'cars nobody drives' 1 '^FAIL ours: empty cars: 12 of 12 .*driven on the other' "$dir/theirs"
street proxy 1 | judge 'driven cars' 0 '^ok   ours: empty cars: 0 of 12' "$dir/theirs"
street ours 0 >"$dir/theirs"
street proxy 0 | judge 'empty on both games' 0 '^--   ours: empty cars: 0 of 0' "$dir/theirs"

# Two of one record a metre apart: a car twice here, unless there too.
pair() { # KIND HOW-MANY
  for t in 10 16; do
    at "01:$t" '[script] street list: our V at 0 0 0'
    at "01:$t" "[script] street list: 7 $1 Vehicle.x default at 9 9 0 yaw 0 flags 0 off -1 v 0 0 lamps 0 wreck 0 detached 0 waiting 0 seats 1 dents 0 parts 0"
    [ "$2" = one ] || at "01:$t" "[script] street list: 8 $1 Vehicle.x default at 10 9 0 yaw 0 flags 0 off -1 v 0 0 lamps 0 wreck 0 detached 0 waiting 0 seats 1 dents 0 parts 0"
    at "01:$t" '[script] street list: 2 vehicle(s), 2 with a body'
  done
}
pair ours one >"$dir/theirs"
pair proxy two | judge 'a car twice' 1 '^FAIL ours: doubles: ' "$dir/theirs"
pair ours two >"$dir/theirs"
pair proxy two | judge 'two cars on both games' 0 '^ok   ours: doubles: two of one record' "$dir/theirs"

bodiless() { # AT
  for t in 10 14 20; do
    at "01:$t" '[script] street list: our V at 0 0 0'
    at "01:$t" "[script] street list: 7 proxy Vehicle.x no body at $1 0 0"
  done
}
bodiless 30 | judge 'a car of the session with no body here' 1 '^FAIL ours: no body: 1 car\(s\) .*7 Vehicle.x for 10 s from 00:01:10'
bodiless 90 | judge 'one far off' 0 '^ok   ours: no body: '

drawn() { at 01:00 "[script] npcs: proxy 9 drawn in seat_front_left of vehicle 1677 Vehicle.x: hips $1 m over its root, head $2 m over its root, in view $3"; }
drawn 0.98 1.64 true | judge 'a rider drawn upright' 1 '^FAIL ours: standing: 1 drawn upright .*proxy 9 hips 0.98 m in Vehicle.x'
drawn 0.66 0.97 true | judge 'a rider sitting' 0 '^ok   ours: standing: 1 '
drawn 0.85 1.30 true | judge 'one between' 0 'standing: .*1 neither sitting nor upright'
drawn 0.98 1.64 false | judge 'one nobody saw' 2 '^--   ours: standing: 1 measure\(s\), none in view'
# Two unlike cars standing, METRES apart (1.63 m, 2026-12-26 17:33).
inside() { # METRES RECORD
  for t in 10 16; do
    at "01:$t" '[script] street list: our V at 0 0 0'
    at "01:$t" "[script] street list: 7 proxy Vehicle.x default at 9 9 0 yaw 0 flags 0 off -1 v 0 0 lamps 0 wreck 0 detached 0 waiting 0 seats 0 dents 0 parts 0"
    at "01:$t" "[script] street list: 8 proxy $2 default at $1 9 0 yaw 0 flags 0 off -1 v 0 0 lamps 0 wreck 0 detached 0 waiting 0 seats 0 dents 0 parts 0"
    at "01:$t" '[script] street list: 2 vehicle(s), 2 with a body'
  done
}
inside 10.63 Vehicle.y | judge 'two cars in one another' 1 '^FAIL ours: in one another: 1 pair\(s\) .*7 and 8, 1.6 m apart for 6 s'
inside 11.3 Vehicle.y | judge 'two cars side by side' 0 '^ok   ours: in one another: '

waits() { at 01:00 'session: waiting for the host, 30 s at most, trying again' && at 01:10 'session: waiting for the host, 30 s at most, trying again'; }
{ waits && at 01:55 x; } | judge 'a guest left waiting' 1 '^FAIL ours: coming back: 1 of 1 .*neither back nor home 55 s later \(30 s at most\)'
{ waits && at 01:20 '[script] session: back by itself, in place' && at 01:55 x; } | judge 'back by itself' 0 '^ok   ours: coming back: 1 wait\(s\) for a lost host, 0 ended'
{ waits && at 01:32 '[script] session: waited for the host in vain: home' && at 01:55 x; } | judge 'home in the end' 0 '^ok   ours: coming back: .* 1 ended at home'

at 01:00 "[script] scene: prop 1 set to the host's grip (-1.000000 m off before)" >"$dir/ours"
want 'a prop in its hand' 0 '^ok   ours: prop: 1 '
at 01:01 "[script] scene: prop 1 did not take the host's grip (0.132825 m off)" >>"$dir/ours"
want 'a prop off its hand' 1 '^FAIL ours: prop: 1 .*prop 1 0.13 m'

dead() { at 01:00 "[script] reaction: proxy 50002 dead in its seat: hips 0.513748 m over its root, head 0.979919 m, ragdoll $1"; }
dead true | judge 'a ragdoll in a seat' 1 '^FAIL ours: dead in a seat: 1 of 1 .*proxy 50002'
dead false | judge 'the death of a seat' 0 '^ok   ours: dead in a seat: 1 '

at 01:00 x | judge 'nothing to judge by is no pass' 2 'run-judge: 0 wrong, 0 right'
echo "tools_run_judge: all passed"
