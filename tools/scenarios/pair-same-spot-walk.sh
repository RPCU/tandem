# Two games: both Vs put on one spot, and each walks off out of the other, 3.5 m to the side and 3.5 m on
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# players.md, "Two Vs on one spot": pair-same-spot has them stand still;
# here each walks. The test field is free ground all round. (A V "held in the
# other" at kabuki-east-road, 2026-12-24, had walked through it and stood
# against the road barrier behind it: fixtures.txt.)
ensure host
partner_join
cmd god on
pcmd god on
# off ours|partner: both on the test field's spot, then that V walks off it.
off() {
  local who=$1 before after moved
  pat test-field
  at test-field
  mark
  pmark
  if [ "$who" = ours ]; then
    query before position
    $game pilot run tools/pilot/routines/step-off.pilot >"$out/pilot-off-ours.log" 2>&1 || fail "our V did not walk out of the partner's: $(grep -E 'FAIL' "$out/pilot-off-ours.log" | tail -1)"
    query after position
  else
    pquery before position
    pgame pilot run tools/pilot/routines/step-off.pilot >"$out/pilot-off-partner.log" 2>&1 || fail "the partner's V did not walk out of ours: $(grep -E 'FAIL' "$out/pilot-off-partner.log" | tail -1)"
    pquery after position
  fi
  moved=$(awk -v a="$before" -v b="$after" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.1f", sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }')
  note "$who: walked $moved m off the other V's spot"
  expect_value "$moved" '>' 3
  # Apart: each game's copy stands in the way again.
  expect 'player [0-9]+: its collider on again \(our V [0-9.]+ m away;' 10
  expect_partner 'player [0-9]+: its collider on again \(our V [0-9.]+ m away;' 10
}
off ours
off partner
happened 2 "Vs that walked off the spot they shared"
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
