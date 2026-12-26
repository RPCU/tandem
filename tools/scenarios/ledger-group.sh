# As a host: one of several people a community posts together is killed; the others stay, alive and in sight, once it is calm again
# shellcheck shell=bash disable=SC2317,SC2154
# needs the pilot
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
since | has -aE 'ledger: group [0-9a-f]+ .*: [2-9][0-9]* alive, 0 kept out, 0 dead' ||
  fail "not staged: no whole group within 60 m of ${spots[*]} (one killed there before in this game: start it anew)"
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
happened "$before" 'people in the group one was killed of'
# Left and entered again: the others stand there, the one killed does not
# come back alive (the game may post it anew: then its copy is kept out).
at "${LEDGER_GROUP_AWAY:-drake-ave}"
pause 15 # settle: the place streams out (no line says when)
at "$where"
mark
# (Its people stream in for some seconds: asked again until they stand there.)
await_report 40 "ledger: group [0-9a-f]+ .*: $((before - 1)) alive, [01] kept out, [01] dead, 1 death\\(s\\) in the ledger" ledger group again
note "back: $(since | grep -aoE 'ledger: (group|no group) .*' | tail -1)"
# (The last word: it may be seen for the moment before it is kept out.)
since | grep -aoE 'ledger: group .*' | tail -1 | has -E 'the one killed: ALIVE' && fail "the one killed stands there alive again, another of them is kept out"
shot ledger-group-back
# The copy kept out for the death is nowhere for our V: it stands unseen at a
# spot our V shoots at, hurting nobody, and walks through (Absent).
mark
cmd ledger group kept
expect 'ledger: (kept out at|none of the last group)' 5
kept=$(since | grep -aoE 'ledger: kept out at .*' | tail -1)
if [ -n "$kept" ]; then
  read -r kx ky kz <<<"$(sed -E 's/.*kept out at ([-0-9.]+) ([-0-9.]+) ([-0-9.]+),.*/\1 \2 \3/' <<<"$kept")"
  # Our V beside it first: it may be posted a stair or a wall away (28.8 m
  # short of it at niwaki-plaza, 2026-12-25).
  beside=''
  for side in "0 -4 0" "0 4 180" "4 0 90" "-4 0 -90"; do
    read -r dx dy yaw <<<"$side"
    if at "$(awk -v x="$kx" -v d="$dx" 'BEGIN { print x + d }') $(awk -v y="$ky" -v d="$dy" 'BEGIN { print y + d }') $(awk -v z="$kz" 'BEGIN { print z + 0.3 }') $yaw" try; then
      beside=1
      break
    fi
  done
  [ -n "$beside" ] || fail "not staged: no ground 4 m from the copy kept out at $kx $ky $kz"
  # (at marks the log past a loading screen: its place asked again.)
  mark
  cmd ledger group kept
  expect 'ledger: kept out at ' 5
  kz=$(awk -v z="$kz" 'BEGIN { print z + 1.3 }')
  mkdir -p "$out"
  cat >"$out/kept-aim.pilot" <<PILOT
limit 90
needs veh == 0
act equip weapon
until weapon == 1 timeout 6
walk $kx $ky within 3 pace walk timeout 40
act look $kx $ky $kz 4
wait 1
PILOT
  cat >"$out/kept-through.pilot" <<PILOT
limit 60
needs veh == 0
repeat 5
  act look $kx $ky $kz 1
  trigger rt 1 0.25
  wait 0.6
end
walk $kx $ky within 0.3 pace walk timeout 15
PILOT
  pilot "$out/kept-aim.pilot"
  mark
  cmd ledger group kept
  expect 'ledger: kept out at .*, health 100[.0]*, our V.s view does not find it' 5
  shot ledger-group-kept
  # Its walk ends on the very spot: a body with its collision stops it 0.7 m off.
  pilot "$out/kept-through.pilot"
  mark
  cmd ledger group kept
  expect 'ledger: kept out at .*, health 100[.0]*,' 5
  note "shot at and walked through: $(since | grep -aoE 'ledger: kept out .*' | tail -1)"
else
  note "none kept out here (the game did not post the one killed anew): not walked through"
fi
reject 'watchdog: game thread silent'
