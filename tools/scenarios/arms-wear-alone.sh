# Our V alone, no session: a glamdoc's style changed six times as a player does, its arms away before each: the parts on it do not pile up
# shellcheck shell=bash disable=SC2154
# (Research appearance.md §13.533.) In a session V had 158 parts, then 626 and
# 2120 after the third and fourth change, and the game died (2026-12-27 18:32);
# the plugin's own hooks do nothing on our V. This says whose it is: tandem is
# there, asked for nothing. Stops at 120 parts that hang from no other, well
# before the engine's 192. ROUNDS=N.
ensure off
worst=0
cmd test arms Items.StrongArms
expect 'test arms: Items.StrongArms .* installed and drawn' 20
pause 3 # settle: put on for the first time
cmd test arms holster
pause 5 # settle: V as at rest
query rest loose
styles=('0 2 3' '3 0 1' '1 1 2' '4 3 0')
for i in $(seq 1 "${ROUNDS:-6}"); do
  # shellcheck disable=SC2086 # three words
  cmd test style strongarms ${styles[$((i % 4))]}
  expect 'test style: strongarms [0-9]+ on' 12
  pause 1.5 # settle: the style on V
  cmd test arms Items.StrongArms
  pause 4 # settle: its arms out
  query drawn loose
  cmd test arms holster
  # (`test style` waits for the arms to be away; changed at once, V had 1478
  # parts after the eighth round and the game died, 2026-12-27 18:58.)
  cmd test style off
  expect 'test style: none' 12
  pause 8 # settle: the parts taken off
  query away loose
  note "round $i: out $drawn, away $away (at rest $rest)"
  mark
  worst=${away##* }
  [ "$worst" -lt 120 ] || fail "round $i: $worst parts hang from no other on our V"
done
[ "$worst" -le $((${rest##* } + 12)) ] || fail "$((worst - ${rest##* })) parts came to stay on our V"
happened 1 'styles changed on our V alone'
reject 'watchdog: game thread silent'
