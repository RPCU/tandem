# Two games: a real storage screen (the car's trunk) and a real shop's screen, opened on each side in turn, slow neither game's world; the four are measured whatever each says, and judged at the end
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# time.md, "Menus": a shop's or the stash's screen once slowed the world to
# 0.05 under no reason scripts could name (2026-11-21). `time speed` measures
# a world for a second and names what slows it: "no reason scripts know" is
# the engine's own. About 3 min. The other menus: pair-guest-menus.
# SHOP_AT: where a vendor stands (a fixture; default kabuki-market, then
# vik-clinic when none is there).
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
cmd god on
pcmd god on
slowed='' screens=0
# screened partner|ours COMMAND: that player's real screen opened by COMMAND
# (`vendor ...`), and both worlds' speed under it, 4 s in (a ripperdoc's screen
# sets its stop a second after it opens, the game's own 0.05 comes two seconds
# after the HUD hides). A slowed world is noted in $slowed, not failed yet: the
# screens after it are measured too.
screened() {
  local who=$1 say=pcmd says=expect_partner waits=pawait here there
  if [ "$who" = ours ]; then say=cmd says=expect waits=await; fi
  shift
  mark
  pmark
  $say "$@"
  # (Up as the game's own screen says it, not as we ask: none, no verdict.)
  $waits "vendor: the shop's screen is up" 15 >/dev/null || happened 0 "of $who's $*: no screen came"
  screens=$((screens + 1))
  pause 4 # settle: what the screen sets late, set (time-based, above)
  cmd time speed
  pcmd time speed
  expect 'time: world speed [0-9.]+ over the test' 8
  expect_partner 'time: world speed [0-9.]+ over the test' 8
  here=$(since | sed -nE 's/.*time: world speed ([0-9.]+) over the test.*/\1/p' | tail -1)
  there=$(psince | sed -nE 's/.*time: world speed ([0-9.]+) over the test.*/\1/p' | tail -1)
  note "SCREEN $who $*: our world at $here, $(since | grep -oE 'speed measured .*' | tail -1); the partner's at $there, $(psince | grep -oE 'speed measured .*' | tail -1)"
  if ! awk -v a="$here" -v b="$there" 'BEGIN { exit !(a >= 0.9 && a <= 1.1 && b >= 0.9 && b <= 1.1) }'; then
    slowed+="${slowed:+; }$who $*: ours $here, the partner's $there"
  fi
  shotpair "pair-menu-screens-$who-${*// /-}"
  $say vendor close
  $says "vendor: the shop's screen closed" 10
  reject 'watchdog: game thread silent'
  reject_partner 'watchdog: game thread silent'
}
# ---- the storage screen: the trunk of our car, both Vs in it ----
at test-field
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
mark
pmark
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_(front_right|back_left|back_right)" 10
await_value seated '~' ' seat_(front_right|back_left|back_right) ' 15 mounted player "$pid"
screened ours vendor trunk
screened partner vendor trunk
# ---- a shop's, the same vendor on each side ----
pcmd vehicle unride
expect_partner 'vehicle ride: out' 10
mkdir -p "$out"
{
  echo 'limit 20'
  echo 'needs veh == 1'
  echo 'act exit'
  echo 'until veh == 0 timeout 12'
} >"$out/out.pilot"
$game pilot run "$out/out.pilot" >"$out/pilot-out.log" 2>&1 || fail "our V did not get out ($out/pilot-out.log)"
found=''
for where in "${SHOP_AT:-kabuki-market}" vik-clinic; do
  at "$where"
  mark
  cmd vendor near
  expect 'vendor: (near|no vendor of our own world) ' 10
  if since | has -a 'vendor: near '; then
    found=$where
    break
  fi
done
[ -n "$found" ] || fail "no vendor of our own world at kabuki-market nor vik-clinic: the shop's screen not measured (slowed so far: ${slowed:-none})"
moved vendor goto
query here position
pat "$(awk '{ print $1 + 1, $2, $3 }' <<<"$here")"
await_preport 30 "vendor: [1-9][0-9]* vendors' proxies" vendor
screened ours vendor own
screened partner vendor open
cmd god off
pcmd god off
happened "$screens" 'real screens opened while both worlds were measured'
[ -z "$slowed" ] || fail "a screen slows a world: $slowed"
