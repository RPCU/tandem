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
# measured WHAT AT WAIT: WAIT seconds on (AT since the screen came, about: a
# look takes one), both worlds run and at full speed. One slowed or paused is
# noted in $slowed, not failed yet.
measured() {
  local what=$1 at=$2 here='' there='' hw='' tw='' said
  pause "$3" # settle: what the screen sets late, set (time-based)
  mark
  pmark
  query hw world
  pquery tw world
  if [ "$hw" = running ] && [ "$tw" = running ]; then
    cmd time speed
    pcmd time speed
    expect 'time: world speed [0-9.]+ over the test' 8
    expect_partner 'time: world speed [0-9.]+ over the test' 8
    here=$(since | sed -nE 's/.*time: world speed ([0-9.]+) over the test.*/\1/p' | tail -1)
    there=$(psince | sed -nE 's/.*time: world speed ([0-9.]+) over the test.*/\1/p' | tail -1)
  fi
  said="ours $hw ${here:-?}, the partner's $tw ${there:-?}"
  note "SCREEN $what, $at s in: $said, $(since | grep -oE 'speed measured .*' | tail -1); the partner's $(psince | grep -oE 'speed measured .*' | tail -1)"
  if ! awk -v a="${here:-0}" -v b="${there:-0}" 'BEGIN { exit !(a >= 0.9 && a <= 1.1 && b >= 0.9 && b <= 1.1) }'; then
    slowed+="${slowed:+; }$what $at s in: $said"
  fi
}
# screened partner|ours NAME UP DOWN OPEN CLOSE: that player's screen opened by
# the command OPEN (its line UP), both worlds' speed under it three times, then
# closed by CLOSE (its line DOWN).
screened() {
  local who=$1 name=$2 up=$3 down=$4 open=$5 close=$6 say=pcmd says=expect_partner
  if [ "$who" = ours ]; then say=cmd says=expect; fi
  mark
  pmark
  # shellcheck disable=SC2086 # (the words, split)
  $say $open
  $says "$up" 15
  screens=$((screens + 1))
  # 1, 5 and 12 s in: a shard's pause came after we had answered it, and a
  # world stood still 12 s in while the first look found it running.
  measured "$who $name" 1 1
  measured "$who $name" 5 3
  measured "$who $name" 12 6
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
