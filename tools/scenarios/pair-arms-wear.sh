# Two games, styled arms worn as a player does: ten times the partner takes another style and pair with its arms away, draws them, puts them away past the time a pair is kept; then two changes at once, then it leaves and joins: no crash, no part left behind on its own V nor on its body here (TINT=off: the plates left as they are)
# shellcheck shell=bash disable=SC2154
# needs two games
# (players.md "Arm cyberware"; research appearance.md §13.533.) The partner's
# game died here at its third style (2026-12-27 16:56), put on 0.3 s after the
# draw: a body there had more than 192 parts that hang from no other. The notes
# have, each round, all the parts and those: its V and its body here, arms out
# and away; at the end the names of those that came to stay. ROUNDS=N.
ensure host
partner_join
rounds=${ROUNDS:-10}
if [ "${TINT:-on}" = off ]; then
  cmd test tint off
  pcmd test tint off
fi
note "tint ${TINT:-on}, $rounds rounds"
cmd test arms Items.StrongArms
expect 'test arms: Items.StrongArms .* installed and drawn' 20
cmd test arms holster
cmd test style strongarms 0 0 1
expect 'test style: strongarms 0 on' 12
cmd test arms Items.StrongArms
pcmd test arms Items.StrongArms
expect_partner 'test arms: Items.StrongArms .* installed and drawn' 20
pause 2 # settle: put on for the first time
pcmd test arms holster
pause 6 # settle: its hands empty, its V as at rest
# parts WHEN: both counts, told; `loose` and `body` are those that hang from
# no other, on its V and on its body here.
parts() {
  local mine theirs
  pquery theirs loose
  query mine loose puppet
  read -r _ loose <<<"$theirs"
  read -r _ body <<<"$mine"
  note "$1: its V $theirs, its body here $mine"
}
names() { # names WHO: of the last count, one a line
  if [ "$1" = v ]; then run_lines partner; else run_lines; fi | tr -d '\r' |
    grep -aoE "loose parts$([ "$1" = v ] || echo ' \(puppet\)'): .*" | tail -1 | sed 's/.*: //' | tr ' ' '\n' | sort
}
said() { run_lines | grep -acE "$1" || true; } # since the game started
swaps0=$(said 'its arms alone are others')
built0=$(said 'their look changed: its body built again')
parts 'at rest'
wear() { # NAME STYLE
  mark
  pmark
  # (Once its arms are away: `test style` waits for it, research §13.533.)
  # shellcheck disable=SC2086 # three words
  pcmd test style strongarms $2
  expect_partner 'test style: strongarms [0-9]+ on, its colours [0-9]+ and [0-9]+' 12
  pause 1.5 # settle: the style on its V, as its player walks out
  pcmd test arms Items.StrongArms
  expect_partner 'test arms: Items.StrongArms .* installed and drawn' 20
  expect 'own arms hidden, Items.StrongArms drawn in its hand' 40
  pause 2 # settle: the parts of the style on both
  parts "$1 ($2), arms out"
}
off() {
  pcmd test arms holster
  pcmd test style off
  expect_partner 'test style: none' 12
  pause "$1" # settle: past the 10 s a pair is kept
}
styles=('0 2 3' '3 0 1' '1 1 2' '4 3 0')
# The last round against the first in its style. (Not against V at rest: a style
# taken off leaves its holstered arms beside the plain ones until the next draw,
# 8 to 12 parts by the style, never more from round to round, 2026-12-28.)
same=$(((rounds - 1) % 4 + 1))
for i in $(seq 1 "$rounds"); do
  wear "round $i" "${styles[$((i % 4))]}"
  out=$loose bodyout=$body
  off 13
  parts "round $i, arms away"
  if [ "$i" = "$same" ]; then
    out0=$out bodyout0=$bodyout loose0=$loose body0=$body
    v0=$(names v) b0=$(names body)
  fi
done
grown=$((loose - loose0 > out - out0 ? loose - loose0 : out - out0))
bodygrown=$((body - body0 > bodyout - bodyout0 ? body - body0 : bodyout - bodyout0))
note "grown since round $same: $grown on its V, $bodygrown on its body here"
swaps=$(($(said 'its arms alone are others') - swaps0))
built=$(($(said 'their look changed: its body built again') - built0))
note "its body here: $swaps change(s) on the same body, $built new bodies"
note "came to stay on its V: $(comm -13 <(echo "$v0") <(names v) | tr '\n' ' ')"
note "came to stay on its body here: $(comm -13 <(echo "$b0") <(names body) | tr '\n' ' ')"
wear 'at once 1' '3 0 1'
off 1
wear 'at once 2' '0 2 3'
mark
pcmd coop leave
expect 'player [0-9]+ left' 13
pause 13 # settle: every pair let go
pcmd coop join "127.0.0.1:$game_port"
expect_partner 'in the session as player [0-9]+' 30
expect 'joined \(player [0-9]+' 15
# (It left with them out, and has them out still: a style waits for them.)
pcmd test arms holster
wear 'after a join' '3 0 1'
note "parts guard: $(run_lines partner | grep -acE 'parts guard: a body') time(s) on the partner's game, $(run_lines | grep -acE 'parts guard: a body') on ours"
cmd test arms holster
pcmd test arms holster
cmd test style off
pcmd test style off
expect 'test style: none' 12
expect_partner 'test style: none' 12
cmd test tint on
pcmd test tint on
[ "$built" = 0 ] || fail 'a change of its arms built its body again'
[ "$grown" -le 4 ] || fail "$grown parts came to stay on its V"
[ "$bodygrown" -le 4 ] || fail "$bodygrown parts came to stay on its body here"
reject 'engine: .*(arm tint|parts guard) off'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
