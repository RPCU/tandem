# Two games: our V (the host) drives its car and the partner quickhacks it: its take control is refused (our car), its brakes and accelerate hacks go to our game, which applies them to the car we drive, and each lets go after its length with our V still at the wheel
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# combat.md, "Cars": a quickhack on the copy of a car another V drives is
# sent (VehicleHack, through the host) to the driver's game, which applies
# it as the police netrunner does to V's car (brakes) or as the quickhack
# does (accelerate); the engine ends each, then the wheel is the driver's
# again (`hacks: the car we drive is ours again`, Hacks.reds).
# To look at: pair-car-hack-brakes (both screens): our car braked to a stop
# on both games, our V at its wheel.
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
cmd god on
pcmd god on
# Our V at the wheel of its own car; the partner sees it there.
mkdir -p "$out"
$game pilot run tools/pilot/routines/mount-car.pilot >"$out/pilot-mount.log" 2>&1 ||
  fail "our V did not take its car: $(tail -2 "$out/pilot-mount.log" | tr '\n' ' ')"
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
# ---- take control: refused, our car ----
mark
pmark
pcmd hack car take
expect_partner "hack car: take quickhack on player 1's car [0-9a-f]+" 10
expect_partner "remote: our V's takeover of [0-9a-f]+ refused: player 1 drives it" 10
reject_partner 'remote: our V drives remotely'
# ---- brakes, on the moving car ----
$game pilot run tools/pilot/routines/car-throttle.pilot >"$out/pilot-throttle.log" 2>&1 &
driver=$!
pause 4 # settle: our car rolling under the held throttle before the hack (no line says it moves)
mark
pmark
pcmd hack car brakes
expect_partner "hack car: brakes quickhack on player 1's car [0-9a-f]+" 10
expect_partner "hacks: our car hack 0 on player 1's car sent to them" 10
expect "hacks: player $pid hacked the car we drive: brakes \\([0-9.]+ s\\)" 10
length=$(since | grep -oE 'hacked the car we drive: brakes \([0-9.]+ s\)' | tail -1 | grep -oE '[0-9.]+ s' | grep -oE '^[0-9.]+')
note "the brakes hack's length: $length s"
shotpair pair-car-hack-brakes
expect "hacks: the car we drive is ours again: player $pid's brakes over after [0-9.]+ s \\(length [0-9.]+ s\\), interrupted (true|false), our V at the wheel true" 30
lasted=$(since | grep -oE "player $pid's brakes over after [0-9.]+ s" | tail -1 | grep -oE '[0-9.]+ s$' | grep -oE '^[0-9.]+')
note "the brakes held $lasted s"
awk -v l="$lasted" -v n="$length" 'BEGIN { exit !(l <= n + 3) }' ||
  fail "the brakes held $lasted s, more than their $length s and a margin"
wait "$driver" || note "our pilot: $(grep -E 'FAIL|WARN' "$out/pilot-throttle.log" | tail -2 | tr '\n' ' ')"
pquery pafter mounted player 1
expect_value "$pafter" '~' ' seat_front_left '
# ---- accelerate, on the car standing ----
mark
pmark
pcmd hack car accelerate
expect_partner "hack car: accelerate quickhack on player 1's car [0-9a-f]+" 10
expect_partner "hacks: our car hack 2 on player 1's car sent to them" 10
expect "hacks: player $pid hacked the car we drive: accelerate \\([0-9.]+ s\\)" 10
length=$(since | grep -oE 'hacked the car we drive: accelerate \([0-9.]+ s\)' | tail -1 | grep -oE '[0-9.]+ s' | grep -oE '^[0-9.]+')
note "the accelerate hack's length: $length s"
expect "hacks: the car we drive is ours again: player $pid's accelerate over after [0-9.]+ s \\(length [0-9.]+ s\\), interrupted false, our V at the wheel true" 40
lasted=$(since | grep -oE "player $pid's accelerate over after [0-9.]+ s" | tail -1 | grep -oE '[0-9.]+ s$' | grep -oE '^[0-9.]+')
note "the accelerate hack held $lasted s"
awk -v l="$lasted" -v n="$length" 'BEGIN { exit !(l <= n + 5) }' ||
  fail "the accelerate hack held $lasted s, more than its $length s and a margin"
pquery pend mounted player 1
expect_value "$pend" '~' ' seat_front_left '
reject 'hacks: the car we drive still hacked after'
reject 'dropped \(we are not driving\)'
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
