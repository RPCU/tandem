# Two games: nobody's phone, wheel or map slows or stops anything the other sees (the guest's car with our V aboard and a walker its game runs, then our car with the guest's V aboard); a real storage and shop screen on each side slows neither; a pause menu, ours or the guest's, stops both games
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# time.md, "Menus". Each menu's slow motion is asked as the game asks it
# (`time menu wheel`: the phone's and the wheels' profile; `map`: its stop),
# without the screen. What we read is the other game's: where the car and the
# walker are there, before and after. The storage and shop screens and the
# pause menu are the real ones. SHOP_AT: where a vendor stands (a fixture;
# default kabuki-market).
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
# metres A B: how far apart two "X Y Z" are, on the flat.
metres() {
  awk -v a="$1" -v b="$2" 'BEGIN { split(a, p, " "); split(b, q, " ")
    printf "%.2f", sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }'
}
# held partner|ours MENU SECONDS LEAST car|walker: under that player's MENU, its
# car or its walker goes LEAST metres or more on the other game in 2 s, and
# its own world keeps its speed.
held() {
  local who=$1 menu=$2 seconds=$3 least=$4 what=$5 before='' after='' far
  local say=pcmd says=expect_partner read=query hears=reject player=$pid whose="the partner's"
  if [ "$who" = ours ]; then say=cmd says=expect read=pquery hears=reject_partner player=1 whose=our; fi
  mark
  pmark
  $say time menu "$menu" "$seconds"
  # (That its slow motion was unset is logged once a session a menu.)
  $says "time: test menu $menu for " 5
  if [ "$what" = car ]; then $read before car player "$player"; else $read before npc "$npc" position; fi
  pause 2 # settle: the two seconds the way is measured over (time-based)
  if [ "$what" = car ]; then $read after car player "$player"; else $read after npc "$npc" position; fi
  [ "$before" != none ] && [ "$after" != none ] || fail "$whose $what is not in the other game's world"
  far=$(metres "$before" "$after")
  note "under $whose $menu, $whose $what went $far m in about 2 s"
  awk -v f="$far" -v l="$least" 'BEGIN { exit !(f >= l) }' ||
    fail "$whose $what stood still or crawled under $whose $menu: $far m ($least at least)"
  $says 'time: world speed (0\.9[0-9]|1\.0)[0-9]* over the test' 5
  $says 'time: test menu over' "$((seconds + 3))"
  # A menu is no time bubble for the other either.
  $hears "time: player $player abilities [1-9]"
  reject 'watchdog: game thread silent'
  reject_partner 'watchdog: game thread silent'
}
# screened partner|ours COMMAND: that player's real screen opened by COMMAND
# (`vendor ...`): both worlds go on at their speed under it, 4 s in (a
# ripperdoc's screen sets its stop a second after it opens, the game's own
# 0.05 comes two seconds after the HUD hides). `time speed` names what slows a
# world that does not: "no reason scripts know" is the engine's own.
screened() {
  local who=$1 say=pcmd says=expect_partner
  if [ "$who" = ours ]; then say=cmd says=expect; fi
  shift
  mark
  pmark
  $say "$@"
  $says "vendor: the shop's screen is up" 15
  pause 4 # settle: what the screen sets late, set (time-based, above)
  shotpair "pair-guest-menus-$who-${*// /-}"
  cmd time speed
  pcmd time speed
  expect "time: our world's speed measured" 5
  expect_partner "time: our world's speed measured" 5
  note "under $who $*: ours $(since | grep -oE 'speed measured .*' | tail -1); the partner's $(psince | grep -oE 'speed measured .*' | tail -1)"
  expect 'time: world speed (0\.9[0-9]|1\.0)[0-9]* over the test' 5
  expect_partner 'time: world speed (0\.9[0-9]|1\.0)[0-9]* over the test' 5
  $say vendor close
  $says "vendor: the shop's screen closed" 10
  reject 'watchdog: game thread silent'
  reject_partner 'watchdog: game thread silent'
}
# ---- a scan is no menu: its bubble holds while a wheel or the phone opens ----
mark
pmark
pcmd time scan 0.25 15
expect "time: player $pid abilities 8 " 5
pcmd time menu wheel 3
expect_partner 'time: test menu wheel for ' 5
expect_partner 'time: test menu over' 6
# (The plugin's line: the scripts list those with an ability only, so theirs
# never says 0, 2026-12-24 07:09.)
reject "player $pid: time abilities 0x0 "
expect "player $pid: time abilities 0x0 " 20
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
held partner map 5 1.5 walker
held partner wheel 5 1.5 walker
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
  held partner "$menu" 4 8 car
  wait "$driver" || note "the partner's drive: $(tail -1 "$out/pilot-partner-$menu.log")"
done
# ---- our car, the partner's V aboard ----
cmd vehicle unride
expect 'vehicle ride: out' 10
{
  echo 'limit 20'
  echo 'needs veh == 1'
  echo 'act exit'
  echo 'until veh == 0 timeout 12'
} >"$out/partner-out.pilot"
pgame pilot run "$out/partner-out.pilot" >"$out/pilot-partner-out.log" 2>&1 ||
  fail "the partner's V did not get out ($out/pilot-partner-out.log)"
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
mark
pmark
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_(front_right|back_left|back_right)" 10
await_value seated '~' ' seat_(front_right|back_left|back_right) ' 15 mounted player "$pid"
for menu in map wheel; do
  $game pilot run tools/pilot/routines/car-throttle.pilot >"$out/pilot-ours-$menu.log" 2>&1 &
  driver=$!
  pause 4 # settle: the car up to its speed before the menu (time-based)
  held ours "$menu" 4 8 car
  wait "$driver" || note "our drive: $(tail -1 "$out/pilot-ours-$menu.log")"
done
# ---- the storage screen, the car's trunk: the stash's own, on each side ----
screened ours vendor trunk
screened partner vendor trunk
# ---- a shop's, the same vendor on each side ----
pcmd vehicle unride
expect_partner 'vehicle ride: out' 10
$game pilot run "$out/partner-out.pilot" >"$out/pilot-ours-out.log" 2>&1 ||
  fail "our V did not get out ($out/pilot-ours-out.log)"
at "${SHOP_AT:-kabuki-market}"
moved vendor goto
query here position
pat "$(awk '{ print $1 + 1, $2, $3 }' <<<"$here")"
await_preport 30 "vendor: [1-9][0-9]* vendors' proxies" vendor
screened ours vendor own
screened partner vendor open
# ---- the pause menu alone stops both games ----
mark
pmark
$game key 1 >/dev/null
expect 'pause: our pause menu opened, pausing everyone' 10
expect_partner 'pause: world paused \(1 player' 10
$game key 1 >/dev/null
expect 'pause: our pause menu closed' 10
expect_partner 'pause: world resumed' 10
mark
pmark
pgame key 1 >/dev/null
expect_partner 'pause: our pause menu opened, pausing everyone' 10
expect 'pause: world paused \(1 player' 10
pgame key 1 >/dev/null
expect_partner 'pause: our pause menu closed' 10
expect 'pause: world resumed' 10
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
