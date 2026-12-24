# Two games, the partner's (a guest's) phone and map slow nothing we see: its car drives on with our V aboard, and a walker its game runs walks on
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# time.md, "Menus". Each menu's slow motion is asked as the game asks it
# (`time menu wheel`: the phone's and the wheels' profile; `map`: its stop),
# without the screen. What we read is our own game's: where the car and the
# walker are here, before and after.
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
# metres A B: how far apart two "X Y Z" are, on the flat.
metres() {
  awk -v a="$1" -v b="$2" 'BEGIN { split(a, p, " "); split(b, q, " ")
    printf "%.2f", sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }'
}
# held MENU SECONDS LEAST car|walker: under the partner's MENU, its car or its
# walker goes LEAST metres or more here in 2 s, and its world keeps its speed.
held() {
  local menu=$1 seconds=$2 least=$3 what=$4 before='' after='' far
  pmark
  pcmd time menu "$menu" "$seconds"
  expect_partner 'would slow the shared world: (refused|unset), no menu slows it' 5
  if [ "$what" = car ]; then query before car player "$pid"; else query before npc "$npc" position; fi
  pause 2 # settle: the two seconds the way is measured over (time-based)
  if [ "$what" = car ]; then query after car player "$pid"; else query after npc "$npc" position; fi
  [ "$before" != none ] && [ "$after" != none ] || fail "the partner's $what is not in our world"
  far=$(metres "$before" "$after")
  note "under the partner's $menu its $what went $far m in about 2 s"
  awk -v f="$far" -v l="$least" 'BEGIN { exit !(f >= l) }' ||
    fail "the partner's $what stood still or crawled under its $menu: $far m ($least at least)"
  expect_partner 'time: world speed (0\.9[0-9]|1\.0)[0-9]* over the test' 5
  expect_partner 'time: test menu over' "$((seconds + 3))"
}
# ---- a walker the partner's game runs ----
cmd god on
pcmd god on
read -r x y z yaw <<<"$(spot test-field)"
pat "$(awk -v x="$x" 'BEGIN { print x + 7 }') $y $z $yaw"
pause 3 # settle: the partner's puppet at its new spot on ours before the walker spawns; no line shows it
mark
pmark
# A 6th Street hooligan: neutral at the test field, and never a story's (Judy
# would stay ours: a quest's NPC is not handed over).
cmd npc spawn 1 Character.rcr_sixthstreet_hooligan_melee1_knife_wa
expect 'npc spawn: 1 gangers ahead' 10
await_report 10 'npc attitude: target npc [1-9][0-9]* Character\.rcr_sixthstreet_hooligan_melee1_knife_wa ' npc attitude target
npc=$(since | sed -nE 's/.*npc attitude: target npc ([0-9]+) Character\.rcr_sixthstreet_hooligan_melee1_knife_wa .*/\1/p' | tail -1)
[ -n "$npc" ] && [ "$npc" != 0 ] || fail "the walker is not among the NPCs we run"
# Handed to the partner's game, our V gone from it (regions.md), then our V
# near enough to see it.
at "$(awk -v x="$x" 'BEGIN { print x + 97 }') $y $z $yaw"
expect_partner "regions: handover in: npc $npc from player [0-9]+ health" 20
at "$(awk -v x="$x" 'BEGIN { print x + 40 }') $y $z $yaw"
pmark
pcmd npc walkpast "$npc"
expect_partner 'npc walkpast: our NPC sent [0-9.]+ m through player [0-9]+.s body' 10
pause 3 # settle: it is on its way before the first measure (no line says so)
held map 5 1.5 walker
held wheel 5 1.5 walker
cmd npc spawn clear
# ---- its car, our V aboard ----
take_car partner
await_value driver '~' ' seat_front_left ' 30 mounted player "$pid"
mark
pmark
cmd vehicle ride
expect "vehicle ride: in player $pid's car, seat seat_(front_right|back_left|back_right)" 10
await_pvalue pseated '~' ' seat_(front_right|back_left|back_right) ' 15 mounted player 1
mkdir -p "$out"
for menu in map wheel; do
  pgame pilot run tools/pilot/routines/car-throttle.pilot >"$out/pilot-partner-$menu.log" 2>&1 &
  driver=$!
  pause 4 # settle: the car up to its speed before the menu (time-based)
  held "$menu" 4 8 car
  wait "$driver" || note "the partner's drive: $(tail -1 "$out/pilot-partner-$menu.log")"
done
cmd god off
pcmd god off
# A menu is no time bubble for the others either.
reject "time: player $pid abilities [1-9]"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
