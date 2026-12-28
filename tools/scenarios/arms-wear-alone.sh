# Our V alone, no session: a glamdoc's style asked for eight times while the arms are out or just going away: it waits for them, and the parts on V do not pile up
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
for i in $(seq 1 "${ROUNDS:-8}"); do
  cmd test arms Items.StrongArms
  pause 3 # settle: its arms out, in the style before
  query drawn loose
  # Asked with the arms out, and again as they go away: put on once, the last.
  cmd test style now off
  expect 'arm style: waits until our V.s arms are away' 5
  cmd test arms holster
  # shellcheck disable=SC2086 # three words
  cmd test style now strongarms ${styles[$((i % 4))]}
  expect 'arm style: put on, our V.s arms are away' 12
  pause 4 # settle: the parts changed
  query away loose
  note "round $i: out $drawn, away $away (at rest $rest)"
  mark
  worst=${away##* }
  [ "$worst" -lt 120 ] || fail "round $i: $worst parts hang from no other on our V"
done
[ "$worst" -le $((${rest##* } + 12)) ] || fail "$((worst - ${rest##* })) parts came to stay on our V"
happened 8 'styles held back until the arms were away'
reject 'watchdog: game thread silent'
