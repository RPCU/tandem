# As a host: one of several people a community posts together is killed; the others stay, alive and in sight, once it is calm again
# shellcheck shell=bash disable=SC2317,SC2154
# Before the fix one of the living was kept out for the death (Ledger.reds
# Buries), 40 ms after it at niwaki-plaza on rc-041d (2026-12-24): "N-2
# alive, 1 kept out".
# Where: LEDGER_GROUP_AT (a fixture or "X Y Z"), else the first of these
# fixtures with a group within 60 m of it.
ensure host
if [ -n "${LEDGER_GROUP_AT:-}" ]; then
  spots=("$LEDGER_GROUP_AT")
else
  spots=(test-field kabuki-market kabuki-east-road h11-basement niwaki-plaza)
fi
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --body female
expect 'joined \(player [0-9]+' 20
cmd god on
for where in "${spots[@]}"; do
  at "$where"
  pause 4 # settle: the people of the place streamed in and shared
  mark
  cmd ledger group
  expect 'ledger: (group [0-9a-f]+ |no group within)' 10
  note "$where: $(since | grep -aoE 'ledger: (group|no group) .*' | tail -1)"
  if since | has -aE 'ledger: group [0-9a-f]+ .*: [2-9][0-9]* alive, 0 kept out, 0 dead'; then
    break
  fi
done
expect 'ledger: group [0-9a-f]+ .*: [2-9][0-9]* alive, 0 kept out, 0 dead' 2
before=$(since | grep -aoE ': [0-9]+ alive, 0 kept out, 0 dead' | tail -1 | grep -oE '[0-9]+' | head -1)
shot ledger-group-before
mark
cmd ledger group kill
await_report 15 'ledger: (group [0-9a-f]+ .*, 1 death\(s\) in the ledger.*; the one killed: lies dead|no group within)' ledger group again
# Calm again: one in a fight is never kept out, so the fault showed only then.
pause 25 # settle: the others' alarm over (the living one went within a second of it)
mark
cmd ledger group again
expect 'ledger: (group|no group) ' 5
note "calm again: $(since | grep -aoE 'ledger: (group|no group) .*' | tail -1)"
expect "ledger: group [0-9a-f]+ .*: $((before - 1)) alive, 0 kept out, 1 dead, 1 death\\(s\\) in the ledger.*; the one killed: lies dead" 2
shot ledger-group-after
# Left and entered again: the others stand there, the one killed does not
# come back alive (the game may post it anew: then its copy is kept out).
at "${LEDGER_GROUP_AWAY:-drake-ave}"
pause 15 # settle: the place streams out (no line says when)
at "$where"
pause 8 # settle: its people streamed in, and the rounds of the share since
mark
cmd ledger group again
expect 'ledger: (group|no group) ' 5
note "back: $(since | grep -aoE 'ledger: (group|no group) .*' | tail -1)"
expect "ledger: group [0-9a-f]+ .*: $((before - 1)) alive, [01] kept out, [01] dead, 1 death\\(s\\) in the ledger" 2
since | has -aE 'the one killed: ALIVE' && fail "the one killed stands there alive again"
shot ledger-group-back
reject 'watchdog: game thread silent'
