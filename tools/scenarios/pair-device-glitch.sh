# Two games: the partner (a guest) glitches a TV's screen (its subliminal message); our copy plays the same message from its puppet, its screen distorted on both, marked "Hacked by" on ours, and it ends on both at once
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-11-29 (sweep)
# devices.md, "A device's quickhack, on every copy" (GlitchScreen on a
# TVControllerPS: the blinding message, QuickHack.BlindHack on who looks).
# Where: DEVICES_AT, else a TV 2 to 30 m from V (find_spot).
# To look at: the screen's distortion on both screens at once; our
# minimap's mark in the partner's colour; both screens plain again.
ensure host
at_device DEVICES_AT tv 2 30
partner_join
cmd device near tv
expect 'devices: nearest tv [0-9a-f]+ [A-Za-z]+ at ' 10
device=$(since | grep -oE 'nearest tv [0-9a-f]+' | tail -1 | cut -d' ' -f3)
note "the TV: $device"
query place device "$device" where
expect_value "$place" '~' '^-?[0-9.]+ -?[0-9.]+ -?[0-9.]+$'
read -r x y z <<<"$place"
pat "$(awk -v x="$x" 'BEGIN { print x + 4.0 }') $y $z"
pnear tv "$device"
cmd device on tv
await_value on '~' '^on, ' 12 device "$device" state
await_pvalue pon '~' '^on, ' 10 device "$device" state
mark
pmark
pcmd device hack glitch "$device"
expect_partner "devices: $device [A-Za-z]+ hacked by our V \\(screen glitch, [0-9.]+ s\\): told" 10
expect "devices: $device [A-Za-z]+ plays player [0-9]+'s screen glitch \\([0-9.]+ s of [0-9.]+\\), from its puppet" 10
await_value ours '~' 'glitching' 12 device "$device" state
pquery theirs device "$device" state
expect_value "$theirs" '~' 'glitching'
expect "devices: $device [A-Za-z]+ marked: hacked by player [0-9]+" 10
shotpair pair-device-glitch
expect "devices: $device [A-Za-z]+ unmarked \\(player [0-9]+'s hack\\)" 60
for _ in $(seq 1 20); do
  pquery pend device "$device" state
  if ! grep -q glitching <<<"$pend"; then break; fi
  sleep 2 # settle: asked every 2 s while it still glitches (no "not" in await_value)
done
if grep -q glitching <<<"$pend"; then fail "the partner's screen still glitches: $pend"; fi
reject "devices: $device [A-Za-z]+ plays player [0-9]+'s hack still"
reject_partner "devices: $device [A-Za-z]+ will not become"
reject 'watchdog: game thread silent'
