# Two games: the partner (a guest) sets off a trap (steam, an industrial arm: an activated device); our copy plays the same activation from its puppet (its animation, its steam, its hit on the NPCs our game runs), marked "Hacked by" on ours a moment, and both end in the same state
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instances a and c)
# needs two games
# devices.md, "A device's quickhack, on every copy" (ActivateDevice on an
# ActivatedDeviceControllerPS).
# Where: DEVICES_AT, else an activated device 2 to 30 m from V (find_spot).
# To look at: the trap going off on both screens at once (its steam, its
# arm's swing), our minimap's mark in the partner's colour.
ensure host
at_device DEVICES_AT activated 2 30
partner_join
cmd device near activated
expect 'devices: nearest activated [0-9a-f]+ [A-Za-z]+ at ' 10
device=$(since | grep -oE 'nearest activated [0-9a-f]+' | tail -1 | cut -d' ' -f3)
note "the trap: $device"
query place device "$device" where
expect_value "$place" '~' '^-?[0-9.]+ -?[0-9.]+ -?[0-9.]+$'
read -r x y _ <<<"$place"
# (Beside our V, whose ground is known, toward the trap: 4 m from the trap
# itself nothing stood under V, 2026-12-25.)
query here position
read -r hx hy hz _ <<<"$here"
pat "$(awk -v x="$x" -v y="$y" -v a="$hx" -v b="$hy" 'BEGIN { dx = x - a; dy = y - b; d = sqrt(dx * dx + dy * dy); if (d < 1) d = 1; printf "%.2f %.2f", a + dx / d * 2, b + dy / d * 2 }') $hz"
pnear activated "$device"
query before device "$device" state
mark
pmark
pcmd device hack activate "$device"
expect_partner "devices: hack activate $device [A-Za-z]+ at [0-9.]+ m: 0(\.0+)? s, by our V" 10
expect_partner "devices: $device [A-Za-z]+ hacked by our V \\(activation, 0(\\.0+)? s\\): told" 10
expect "devices: $device [A-Za-z]+ plays player [0-9]+'s activation \\(0(\\.0+)? s of 0(\\.0+)?\\), from its puppet" 10
expect "devices: $device [A-Za-z]+ marked: hacked by player [0-9]+" 10
shotpair pair-device-steam
await_value ours != "$before" 14 device "$device" state
await_pvalue theirs = "$ours" 10 device "$device" state
expect "devices: $device [A-Za-z]+ unmarked \\(player [0-9]+'s hack\\)" 15
compare devices "$device"
reject "devices: $device [A-Za-z]+ plays player [0-9]+'s hack still"
reject_partner "devices: $device [A-Za-z]+ will not become"
reject 'watchdog: game thread silent'
