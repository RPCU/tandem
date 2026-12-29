# Our V alone, no session: another gorilla arms' style twelve times in a row, the arms never drawn between (styles tried at a glamdoc): the parts on V do not pile up
# shellcheck shell=bash disable=SC2154
# (Research appearance.md §13.533.) A style taken off with the arms away leaves
# its holstered arms on V until the next draw (2026-12-28): whether each change
# in a row adds its own is what this asks. Stops at 120 parts that hang from no
# other, well before the engine's 192. ROUNDS=N.
ensure off
cmd test arms Items.StrongArms
expect 'test arms: Items.StrongArms .* installed and drawn' 20
pause 3 # settle: put on for the first time
cmd test arms holster
pause 5 # settle: V as at rest
query rest loose
styles=('0 2 3' '3 0 1' '1 1 2' '4 3 0')
for i in $(seq 1 "${ROUNDS:-12}"); do
  mark
  # shellcheck disable=SC2086 # three words
  cmd test style now strongarms ${styles[$((i % 4))]}
  expect 'test style: strongarms [0-9]+ on' 5
  pause 4 # settle: the parts changed
  query now loose
  note "change $i: $now (at rest $rest)"
  [ "${now##* }" -lt 120 ] || fail "change $i: ${now##* } parts hang from no other on our V"
  [ "$i" != 4 ] || fourth=${now##* }
done
cmd test arms Items.StrongArms
pause 3 # settle: drawn, the old ones gone
query drawn loose
note "drawn after them: $drawn"
cmd test arms holster
[ "${now##* }" -le $((fourth + 4)) ] || fail "$((${now##* } - fourth)) more parts on our V than after the fourth change"
happened 12 "styles changed with the arms never drawn"
reject 'watchdog: game thread silent'
