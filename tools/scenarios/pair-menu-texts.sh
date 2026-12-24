# Two games: the real phone, a real shard's text and the guest's real map, opened one after the other, slow neither game's world; each is measured whatever the others say, and judged at the end
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# time.md, "Menus". The screens round-1 (2026-12-24) had not shown; a trunk's
# and a shop's: pair-menu-screens, all menus with someone moving:
# pair-guest-menus. No V is moved: both stay where the reset put them.
ensure host
partner_join
cmd god on
pcmd god on
slowed='' screens=0
# screened partner|ours NAME UP DOWN OPEN CLOSE: that player's screen opened by
# the command OPEN (its line UP), both worlds' speed under it, 3 s in, then
# closed by CLOSE (its line DOWN). A slowed world is noted in $slowed, not
# failed yet: the screens after it are measured too.
screened() {
  local who=$1 name=$2 up=$3 down=$4 open=$5 close=$6 say=pcmd says=expect_partner waits=pawait here there
  if [ "$who" = ours ]; then say=cmd says=expect waits=await; fi
  mark
  pmark
  # shellcheck disable=SC2086 # (the words, split)
  $say $open
  # (Up as the game's own screen says it, not as we ask: none, no verdict.)
  $waits "$up" 15 >/dev/null || happened 0 "of $who's $name: no screen came"
  screens=$((screens + 1))
  pause 3 # settle: what the screen sets late, set (time-based)
  cmd time speed
  pcmd time speed
  expect 'time: world speed [0-9.]+ over the test' 8
  expect_partner 'time: world speed [0-9.]+ over the test' 8
  here=$(since | sed -nE 's/.*time: world speed ([0-9.]+) over the test.*/\1/p' | tail -1)
  there=$(psince | sed -nE 's/.*time: world speed ([0-9.]+) over the test.*/\1/p' | tail -1)
  note "SCREEN $who $name: our world at $here, $(since | grep -oE 'speed measured .*' | tail -1); the partner's at $there, $(psince | grep -oE 'speed measured .*' | tail -1)"
  if ! awk -v a="$here" -v b="$there" 'BEGIN { exit !(a >= 0.9 && a <= 1.1 && b >= 0.9 && b <= 1.1) }'; then
    slowed+="${slowed:+; }$who $name: ours $here, the partner's $there"
  fi
  shotpair "pair-menu-texts-$who-$name"
  # shellcheck disable=SC2086 # (the words, split)
  $say $close
  $says "$down" 10
  reject 'watchdog: game thread silent'
  reject_partner 'watchdog: game thread silent'
}
screened partner map 'activities: in hub_menu' 'activities: out of ' 'time screen map' 'time screen close'
screened partner shard 'activities: in shard' 'activities: out of shard' 'time screen shard' 'time screen close'
screened ours shard 'activities: in shard' 'activities: out of shard' 'time screen shard' 'time screen close'
screened partner phone 'phone: the contacts list shows [0-9]+ player\(s\) first' 'phone: closing the contacts list' 'phone open' 'phone close'
screened ours phone 'phone: the contacts list shows [0-9]+ player\(s\) first' 'phone: closing the contacts list' 'phone open' 'phone close'
cmd god off
pcmd god off
happened "$screens" 'real screens opened while both worlds were measured'
[ -z "$slowed" ] || fail "a screen slows a world: $slowed"
