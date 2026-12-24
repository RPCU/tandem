# Two games, the partner's weapons in its puppet's hands: on foot and crouched with each kind of weapon (pistol, revolver, SMG, rifle, shotgun, sniper rifle, katana, hammer), then a pistol seated as our car's passenger leaning out, at the wheel of its own car in driver combat and on its own bike; our game's grip watch never finds the weapon off the puppet's hand
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# Item 32 (2026-12-23): the partner's pistol 40 cm from its puppet's hand,
# seated in our car, mode 2: the item on its WeaponRight slot, that slot
# 0.42 m from the hand (0.08 m on foot; a1930b's probe). The grip watch
# (GripWatch.reds, every game with test = on) reads ten times a second,
# for each other V's puppet, the item in its WeaponRight slot against its
# RightHand slot (over 0.2 m for half a second: `grip watch: player P's
# item off its right hand`) and a ranged weapon's muzzle against the hand
# (over its reach: `…'s muzzle off …`). Its state lines (`grip watch:
# player P, right hand: <state>; <positions>`) carry every position at
# each change, for the cause when it fails.
# Crouched and aiming stands in for cover (no cover object at the spot).
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
query here position
read -r hx hy hz hyaw <<<"$here"
# The partner 2.5 m in front of our V, facing it (pair-arms.sh).
front=$(awk -v x="$hx" -v y="$hy" -v z="$hz" -v w="$hyaw" 'BEGIN { r = w * 3.14159265 / 180
  printf "%.2f %.2f %.2f %.1f\n", x - 2.5 * sin(r), y + 2.5 * cos(r), z, w + 180 }')
cmd god on
pcmd god on
# grip_read STAGE: what the watch found off a hand since the mark, kept for
# the end: every stage has its pictures before any is judged (the first
# weapon off its limit ended the run without one, 2026-12-24).
grips_off='' grips=0
grip_read() {
  local off
  synced
  off=$(since | grep -oE "grip watch: player $pid's (item|muzzle) off its (right|left) hand: .*\)\);" || true)
  grips=$((grips + $(since | grep -cE "grip watch: player $pid, right hand: .*holds Items\." || true)))
  [ -z "$off" ] || grips_off+="$1: $off"$'\n'
  note "$1: ${off:-every weapon at its hand}"
}
# ---- on foot: each kind of weapon, standing, aiming, crouched, crouched and aiming ----
mkdir -p "$out" # the pilots' logs (2026-12-24: the first redirect found no folder, the pilot never ran)
for item in Items.Preset_Lexington_Default Items.Preset_Overture_Default Items.Preset_Saratoga_Default \
  Items.Preset_Ajax_Default Items.Preset_Carnage_Default Items.Preset_Grad_Default \
  Items.Preset_Katana_Default Items.Preset_Hammer_Default; do
  pat "$front"
  pcmd test give "$item"
  expect_partner "test give: $item given \(.*\), drawn" 10
  expect "grip watch: player $pid, right hand: on foot, holds $item " 15
  pause 2 # settle: the weapon drawn and its meshes streamed in before the picture; no line says when
  shotpair "pair-hand-grip-${item#Items.}"
  magick "$out/pair-hand-grip-${item#Items.}.png" -gravity center -crop 40%x70%+0+0 +repage -resize 200% \
    "$out/pair-hand-grip-${item#Items.}-close.png" || note "no close-up of $item"
  pgame pilot run tools/pilot/routines/grip-poses.pilot >"$out/pilot-partner-${item#Items.}.log" 2>&1 ||
    note "the partner's poses with $item: $(grep -E 'FAIL|WARN' "$out/pilot-partner-${item#Items.}.log" | tail -2 | tr '\n' ' ')"
  expect "grip watch: player $pid, right hand: crouched, holds $item " 5
done
grip_read on-foot
# ---- seated: our car's passenger, leaning out (mode 2) ----
pcmd test give Items.Preset_Lexington_Default
expect_partner 'test give: Items.Preset_Lexington_Default given \(.*\), drawn' 10
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
mark
pmark
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_(front_right|back_left|back_right)" 10
await_value seated '~' ' seat_(front_right|back_left|back_right) ' 15 mounted player "$pid"
pause 2 # settle: the seat's entry animation ends before the draw (pair-car-gunfight); no line says it
await_pvalue pworld = running 15 world
pcmd wheels draw
expect_partner 'wheels: draw in seat_[a-z_]+ of vehicle [0-9]+ \(copy of player 1\): no weapons false, no combat false' 5
await_value hmode = 2 10 weapons player "$pid"
expect "grip watch: player $pid, right hand: in a car, seat_[a-z_]+, mode 2, holds Items.Preset_Lexington_Default " 10
pause 5 # the watch reads the leaning puppet for 5 s; a weapon off its hand is said after 0.5 s
shotpair pair-hand-grip-passenger
grip_read passenger
pcmd vehicle unride
expect_partner 'vehicle ride: out' 10
# ---- seated: at the wheel of its own car, driver combat (mode 1) ----
take_car partner
await_value pdriver '~' ' seat_front_left ' 30 mounted player "$pid"
mark
pmark
pause 2 # settle: the seat's entry animation ends before the draw (pair-car-gunfight); no line says it
pcmd wheels draw
expect_partner 'wheels: draw in seat_front_left of vehicle [0-9]+ ' 5
await_value hmode = 1 10 weapons player "$pid"
expect "grip watch: player $pid, right hand: in a car, seat_front_left, mode 1, holds Items.Preset_Lexington_Default " 10
pause 5 # the watch reads the driver's puppet for 5 s
shotpair pair-hand-grip-driver
grip_read driver
# ---- on its own bike, its pistol drawn ----
# `garage bike` makes a bike of its garage the active vehicle and calls it
# (a test save with none: one unlocked for this game run); the test reset
# locks it again and puts the active car back.
pgame pilot run tools/pilot/routines/leave-car.pilot >"$out/pilot-partner-leave.log" 2>&1 ||
  fail "the partner did not leave its car: $(tail -2 "$out/pilot-partner-leave.log" | tr '\n' ' ')"
pcmd garage bike
expect_partner 'garage: our bike [^ ]+ called' 10
take_car partner
await_value pbiker '~' ' seat_front_left ' 30 mounted player "$pid"
mark
pmark
pcmd test give Items.Preset_Lexington_Default
expect_partner 'test give: Items.Preset_Lexington_Default given \(.*\), drawn' 10
pause 2 # settle: the bike's entry animation ends before the draw (pair-car-gunfight); no line says it
pcmd wheels draw
expect_partner 'wheels: draw in seat_front_left of vehicle [0-9]+ ' 5
expect "grip watch: player $pid, right hand: on a bike, seat_front_left, mode [0-9]+, holds Items.Preset_Lexington_Default " 15
pause 5 # the watch reads the rider's puppet for 5 s
shotpair pair-hand-grip-bike
grip_read bike
cmd god off
pcmd god off
happened "$grips" 'states of a weapon in the hand read'
[ -z "$grips_off" ] || fail "a weapon off its hand: $grips_off"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
