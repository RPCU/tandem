# Two games: a pane the partner breaks breaks on our screen too, and the session's record of what broke is the same on both
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-11-28 (#148)
# Where: GLASS_AT (a fixture or "X Y Z"; unset: found in game, find_glass:
# a placed entity with a destruction part whole within 30 m, a Window, a
# DisplayGlass, a road sign).
# Verdict: the partner's game breaks the entity found (its part's own
# trigger, else an impulse at it), its hook tells the break, our game
# replays it, and both games then count the entity's part fractured.
# To look at: the pane shatters on both screens (the pieces fall each
# game's own way), nobody is hurt.
ensure host
find_glass
partner_join
# The partner 2 m behind our V. (Put on our V's own spot, the two bodies
# pushed each other 104 m down the street in 26 s, breaking what they ran
# into, 2026-12-01.)
read -r gx gy gz <<<"$glass_spot"
gy=$(awk -v y="$gy" 'BEGIN { print y - 2.0 }')
pat "$gx $gy $gz 0"
mark
pmark
cmd glass
expect 'objects: [0-9]+ break\(s\) told, [0-9]+ replayed' 5
# The first found whole on the partner's game too (a part an earlier run
# broke stays broken there while the street is loaded, 2026-11-28), broken
# by the partner: its part's trigger, else an impulse at it, as a blast
# would. Its hook must tell the break, naming the entity (6 s at most).
told='' tries=0
for hex in "${glass_found[@]}"; do
  ((tries < 4)) || break
  pmark
  pcmd glass at "$hex"
  line=$(pawait "glass: $hex " 5) || line="glass: $hex no answer"
  if ! [[ $line =~ :\ [1-9][0-9]*\ part\(s\),\ 0\ fractured ]]; then
    note "partner: ${line#*glass: }: not whole there"
    continue
  fi
  tries=$((tries + 1))
  pmark
  pcmd glass part "$hex"
  expect_partner "glass: part [^ ]+ of $hex \\(fractured false\\): triggered" 5
  if pawait "glass: part [^ ]+ of $hex broke here at \\(.*\\): told" 6 >/dev/null; then
    told=$hex
    break
  fi
  note "partner: $hex's part triggered, no break told: an impulse at it"
  pcmd glass break "$hex"
  expect_partner 'glass: an impulse of [0-9.]+ m at \(' 5
  if pawait "glass: part [^ ]+ of $hex broke here at \\(.*\\): told" 6 >/dev/null; then
    told=$hex
    break
  fi
done
[ -n "$told" ] || fail "the partner's game told no break of what it broke (${#glass_found[@]} found, $tries tried)"
note "the partner broke $told"
expect "glass: player [0-9]+ broke part [^ ]+ of $told: triggered here" 10
# Broken on both games, as each game's own part says.
mark
cmd glass at "$told"
expect "glass: $told \\(.*\\) at .*: [1-9][0-9]* part\\(s\\), [1-9][0-9]* fractured" 5
pmark
pcmd glass at "$told"
expect_partner "glass: $told \\(.*\\) at .*: [1-9][0-9]* part\\(s\\), [1-9][0-9]* fractured" 5
pause 2 # settle: the screenshot shows the pane broken
shot pair-glass
cmd glass
expect 'objects: [0-9]+ break\(s\) told, [1-9][0-9]* replayed' 5
compare glass
reject 'watchdog: game thread silent'
