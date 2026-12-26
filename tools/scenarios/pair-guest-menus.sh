# Two games: nobody's phone, wheel or map slows or stops anything the other sees (the guest's car with our V aboard and a walker its game runs, then our car with the guest's V aboard); a pause menu, ours or the guest's, stops both games
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# time.md, "Menus". Each menu's slow motion is asked as the game asks it
# (`time menu wheel`: the phone's and the wheels' profile; `map`: its stop),
# without the screen. What we read is the other game's: where the car and the
# walker are there, before and after. The pause menu is the real one; a real
# storage's and shop's screen: pair-menu-screens.
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
# metres A B: how far apart two "X Y Z" are, on the flat.
metres() {
  awk -v a="$1" -v b="$2" 'BEGIN { split(a, p, " "); split(b, q, " ")
    printf "%.2f", sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }'
}
menus=0 # whose slow motion was asked while the other's game was measured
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
  menus=$((menus + 1))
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
# (39 m off, where our V has stood before: 40 m along x there is no ground,
# round-1 2026-12-24, nothing traced under it in 45 s.)
at "$(awk -v x="$x" 'BEGIN { print x - 11 }') $(awk -v y="$y" 'BEGIN { print y - 37.5 }') $z $yaw"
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
# One drive for both menus, by the game's AutoDrive: the throttle held straight
# ahead left the car in a wall, the second menu measured one that stood
# (2026-12-24, twice).
{
  echo 'limit 150'
  echo 'needs veh == 1'
  echo 'until autoavail == 1 timeout 15'
  echo 'act autodrive on'
  echo 'until auto == 1 timeout 5'
  echo 'until speed > 8 timeout 80' # (AutoDrive waits for a light, for somebody in the road)
  echo 'wait 24'
  echo 'optional act autodrive off'
  echo 'trigger lt 1 3'
  echo 'optional until speed < 0.5 timeout 10'
} >"$out/menus-drive.pilot"
# menus_drive GAME LOG: that game's V drives, $driver its pilot; back once the
# car goes 8 m/s.
menus_drive() {
  $1 pilot run "$out/menus-drive.pilot" >"$2" 2>&1 &
  driver=$!
  for _ in $(seq 1 380); do
    ! grep -q 'ok: until speed > 8' "$2" || return 0
    kill -0 "$driver" 2>/dev/null || break
    sleep 0.25
  done
  fail "not staged: the car did not get going: $(grep -E 'FAIL|ok:' "$2" | tail -1)"
}
menus_drive pgame "$out/pilot-partner-menus.log"
for menu in map wheel; do
  held partner "$menu" 4 8 car
done
wait "$driver" || note "the partner's drive: $(tail -1 "$out/pilot-partner-menus.log")"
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
menus_drive "$game" "$out/pilot-ours-menus.log"
for menu in map wheel; do
  held ours "$menu" 4 8 car
done
wait "$driver" || note "our drive: $(tail -1 "$out/pilot-ours-menus.log")"
# ---- a scan is no menu: its bubble holds while a wheel or the phone opens ----
mark
pmark
pcmd time scan 0.25 15
expect "time: player $pid abilities 8 " 5
pcmd time menu wheel 3
expect_partner 'time: test menu wheel for ' 5
expect_partner 'time: test menu over' 6
# (An ability that ends is told as its bubble's end.)
reject "time: bubble of player $pid ended"
expect "time: bubble of player $pid ended" 20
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
happened "$menus" 'times a menu'"'"'s slow motion was asked, the other'"'"'s game measured'
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
