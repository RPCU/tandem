# Two games, styled arms worn as a player does: twelve times the partner takes another style and pair, its arms off and on again past the time a pair is kept, then two changes at once, then it leaves and joins: no crash on either game, no part left behind on its own V, its colours here each time
# shellcheck shell=bash disable=SC2154
# needs two games
# (players.md "Arm cyberware"; research appearance.md §13.533.) The partner's
# game died here at its third style (2026-12-27 16:56): its own V had more than
# 192 parts that hang from no other. `loose` is what its V has with its arms
# away, at the start and after each round: it must not grow. ROUNDS=N.
ensure host
partner_join
rounds=${ROUNDS:-12}
cmd test arms Items.StrongArms
expect 'test arms: Items.StrongArms .* installed and drawn' 20
cmd test style strongarms 0 0 1
expect 'test style: strongarms 0 on' 5
pcmd test arms holster
pause 6 # settle: its hands empty
pquery first loose
read -r _ loose0 <<<"$first"
note "its V at the start: $first (all, hanging from no other)"
most=0
# wear NAME STYLE: its arms out in that style, its colours on this game.
wear() {
  local name=$1 parts loose
  mark
  pmark
  pcmd test arms Items.StrongArms
  expect_partner 'test arms: Items.StrongArms .* installed and drawn' 20
  # shellcheck disable=SC2086 # three words
  pcmd test style strongarms $2
  expect_partner 'test style: strongarms [0-9]+ on, its colours [0-9]+ and [0-9]+' 5
  # (Those of a pair it wore before are there already: nothing is said.)
  expect "own arms hidden, Items.StrongArms drawn in its hand" 40
  pause 2 # settle: the parts of the style on its V
  pquery parts loose
  read -r _ loose <<<"$parts"
  [ "$loose" -le "$most" ] || most=$loose
  note "$name ($2): its V $parts"
  [ "$loose" -lt 180 ] || fail "$name: its V has $loose parts that hang from no other (192 is the engine's end)"
}
off() {
  pcmd test arms holster
  pcmd test style off
  pause "$1" # settle: past the 10 s a pair is kept
}
styles=('0 2 3' '3 0 1' '1 1 2' '4 3 0')
for i in $(seq 1 "$rounds"); do
  wear "round $i" "${styles[$((i % 4))]}"
  off 13
  pquery parts loose
  read -r _ loose <<<"$parts"
  note "round $i, arms away: its V $parts"
  [ "$loose" -le $((loose0 + 12)) ] || fail "round $i: $((loose - loose0)) parts stay on its V"
done
wear 'at once 1' '3 0 1'
off 1
wear 'at once 2' '0 2 3'
mark
pcmd coop leave
expect 'player [0-9]+ left' 13
pause 13 # settle: every pair let go
# shellcheck disable=SC2154 # scenario.sh's
pcmd coop join "127.0.0.1:$game_port"
expect_partner 'in the session as player [0-9]+' 30
expect 'joined \(player [0-9]+' 15
wear 'after a join' '3 0 1'
note "the most on its V: $most of 192"
cmd test style off
pcmd test style off
pcmd test arms holster
reject 'engine: .*arm tint off'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
