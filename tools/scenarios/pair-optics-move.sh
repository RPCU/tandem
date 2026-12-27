# Two games, through the eyes of a partner on the move: the partner's V looks through ours while our V walks past an enemy (the scanner's own keys hack it), then gets into its car and drives off; the picture stays at our eyes, the hack lands on that enemy, past 220 m the look ends in words and the partner's V is free
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# remote-views.md, "Through a partner's optics". To look at, the pictures that
# end in -partner (what the one who looks sees):
#   pair-optics-walk    the enemy in the middle, nothing of our V's head or arms' inside
#   pair-optics-panel   the quickhack panel on the enemy
#   pair-optics-seat    from the driver's seat, the car standing
#   pair-optics-drive   the same at speed: the dashboard where a driver has it
# (A sprint with turns: seen upright, 0.71 to 0.78 m from the head, 2026-12-27.)
allow_fallback "hit shown by twitch"
ensure host
at test-field
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
cmd god on
pcmd god on
cmd police off
expect 'police: off for the test' 5
# 7 m aside, out of our V's way.
pat "$(spot test-field | awk '{ print $1 + 7, $2 - 4, $3, $4 }')"
expect 'comms: link with [^ ]+: [0-2] -> 3' 20
worst=0 samples=0
# eyes WHERE MOST: how far the partner's picture is from the head it looks from
# (0.3 m ahead of it by design), "on foot" or "seated".
eyes() {
  local at metres
  pquery at optics eyes
  # (seated: the look may end by the distance as it is asked)
  if [ "$at" = none ] && [ "$1" = seated ] && pawait 'optics: our own eyes again \(Optics-Far\)' 2 >/dev/null; then return 0; fi
  expect_value "$at" '~' "^[0-9.]+ m $1\$"
  metres=${at%% *}
  expect_value "$metres" '<=' "$2"
  samples=$((samples + 1))
  worst=$(awk -v a="$worst" -v b="$metres" 'BEGIN { print (a + 0 > b + 0 ? a : b) }')
}
# begun LOG LINE: the pilot in the background has come that far.
begun() {
  for _ in $(seq 1 120); do
    ! grep -q "$2" "$1" || return 0
    sleep 0.25
  done
  fail "not staged: our V's pilot never came to '$2': $(tail -2 "$1" | tr '\n' ' ')"
}
staged
# ---- the look, and our V past an enemy ----
mark
pmark
pcmd optics look
expect_partner 'optics: looking through [^ ]+ optics \(player 1\), our V held where it stands' 5
expect_partner 'optics: watching through the partner.s camera \(fov [0-9.]+\)' 10
expect_partner "optics: the look passes through the partner's body" 5
expect "optics: player $pid looks through our optics" 5
cmd npc hostile standing 12
expect 'npc hostile: .* spawning \(true\)' 10
pause 2 # settle: the ganger's proxy stands on the partner's game
$game pilot run tools/pilot/routines/optics-past.pilot >"$out/pilot-past.log" 2>&1 &
walker=$!
begun "$out/pilot-past.log" PASSING
eyes 'on foot' 1.0
eyes 'on foot' 1.0
shotpair pair-optics-walk
# ---- the hack, by the scanner's own keys (Tab held, F) ----
pmark
mark
pgame hold 5 15 >/dev/null &
keys=$!
pause 2 # settle: the scanner up, the panel on what it finds
pcmd test query scan
expect_partner 'test query: scan = scanner on, target npc [0-9]+ [0-9.]+ m, panel open' 5
shotpair pair-optics-panel
pgame hold 0.1 33 >/dev/null
expect_partner 'hacks: our upload of .* on proxy [0-9]+ sent to the host' 8
expect "hacks: player $pid uploads .* on npc [0-9]+" 5
wait "$keys" || true
reject_partner 'optics: the player leaves the view'
# On whom: the NPC the partner's scanner names is the one our game was asked to
# hack, by its number, one that fights (a passer-by does not), at one place on
# both games. (Where it was spawned says nothing: it moves as it fights.)
scanned=$(psince | grep -oE 'test query: scan = scanner on, target npc [0-9]+' | tail -1 | grep -oE '[0-9]+$' || true)
hacked=$(since | grep -oE "hacks: player $pid uploads .* on npc [0-9]+" | tail -1 | grep -oE '[0-9]+$' || true)
expect_value "$hacked" = "$scanned"
if [ -n "$hacked" ]; then
  query fights npc "$hacked" combat
  expect_value "$fights" = combat
  query spot_here npc "$hacked" position
  pquery spot_there npc "$hacked" position
  off=$(awk -v a="$spot_here" -v b="$spot_there" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.1f", sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2) }')
  expect_value "$off" '<=' 3
fi
happened "$(since | grep -cE "hacks: player $pid uploads " || true)" 'hacks through the eyes of a V that walks'
eyes 'on foot' 1.0
wait "$walker" || note "our V's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-past.log" | tail -2 | tr '\n' ' ')"
cmd npc hostile clear
reject_partner 'optics: our own eyes again'
pcmd optics off
expect_partner 'optics: our own eyes again \(Optics-Left\)' 5
# ---- into our car and off ----
# Our car first, before the look: called, it parks where it finds room (90 m off,
# our V put beside it behind a loading screen: no view for 2 s, and the look
# ended by its own rule, 2026-12-27). Out of it again; the partner stays where it
# is, within reach (200 m).
take_car
await_value driver '~' ' seat_front_left ' 30 mounted
$game pilot run tools/pilot/routines/leave-car.pilot >"$out/pilot-leave.log" 2>&1 ||
  fail "not staged: our V did not get out of its car: $(tail -2 "$out/pilot-leave.log" | tr '\n' ' ')"
await_pvalue pdriver = none 20 mounted player 1
query ours_at position
pquery theirs_at position
apart=$(awk -v a="$ours_at" -v b="$theirs_at" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.0f", sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2) }')
note "our V beside its car, $apart m from the partner's"
awk -v d="$apart" 'BEGIN { exit !(d < 190) }' || fail "not staged: our car parked $apart m from the partner, out of a look's reach"
mark
pmark
pcmd optics look
expect_partner 'optics: watching through the partner.s camera \(fov [0-9.]+\)' 10
eyes 'on foot' 1.0
$game pilot run tools/pilot/routines/mount-car.pilot >"$out/pilot-back.log" 2>&1 ||
  fail "not staged: our V did not get back in: $(tail -2 "$out/pilot-back.log" | tr '\n' ' ')"
expect_partner "optics: the look passes through the partner's vehicle" 10
pause 5 # settle: the seat's entry animation ends (no line says it; at 2 s the picture still leant)
reject_partner 'optics: our own eyes again'
eyes seated 1.0
shotpair pair-optics-seat
$game pilot run tools/pilot/routines/autodrive.pilot >"$out/pilot-drive.log" 2>&1 &
walker=$!
pause 5 # measure: at speed by then
over=''
for n in 1 2 3 4 5 6 7 8; do
  if psince | has 'optics: our own eyes again'; then
    over=1
    break
  fi
  eyes seated 1.5
  # Three: the wheel and the dash lie alike in each when the picture keeps to its seat.
  case $n in 1) shotpair pair-optics-drive ;; 4 | 7) shotpair "pair-optics-drive-$n" ;; esac
done
wait "$walker" || note "our V's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -2 | tr '\n' ' ')"
if [ -n "$over" ]; then
  expect_partner 'optics: our own eyes again \(Optics-Far\)' 2
else
  note 'our car stayed within 220 m: the look goes on, ended here'
  reject_partner 'optics: our own eyes again'
  pcmd optics off
  expect_partner 'optics: our own eyes again \(Optics-Left\)' 5
fi
note "the picture at most $worst m from the head it looks from, $samples samples"
expect "optics: player $pid no longer looks through our optics" 10
# ---- the partner's V whole and free ----
pquery after optics eyes
expect_value "$after" = none
pquery stood position
pgame pilot run tools/pilot/routines/step-ahead.pilot >"$out/pilot-free.log" 2>&1 ||
  fail "the partner's V does not walk after the look: $(grep -E 'FAIL|WARN' "$out/pilot-free.log" | tail -2 | tr '\n' ' ')"
pquery walked position
moved=$(awk -v a="$stood" -v b="$walked" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.1f", sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2) }')
expect_value "$moved" '>=' 1.5
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
