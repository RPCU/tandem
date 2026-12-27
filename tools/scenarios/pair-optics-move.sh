# Two games, through the eyes of a partner on the move: the partner's V looks through ours while our V walks past an enemy (the scanner's own keys hack it), sprints and turns, then drives off; the picture stays at our eyes, the hack lands on that enemy, past 220 m the look ends in words and the partner's V is free
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# remote-views.md, "Through a partner's optics". To look at, the pictures that
# end in -partner (what the one who looks sees):
#   pair-optics-walk    the enemy in the middle, nothing of our V's head or arms' inside
#   pair-optics-panel   the quickhack panel on the enemy
#   pair-optics-sprint  the street, upright, no body part across it
#   pair-optics-drive   from the driver's seat, the dashboard where a driver has it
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
  expect_value "$at" '~' "^[0-9.]+ m $1\$"
  metres=${at%% *}
  expect_value "$metres" '<=' "$2"
  samples=$((samples + 1))
  worst=$(awk -v a="$worst" -v b="$metres" 'BEGIN { print a > b + 0 ? a : b }')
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
enemy=$(since | grep -oE 'npc hostile: in sight at \([-0-9., ]+\)' | tail -1 | grep -oE '[-0-9.]+' | tr '\n' ' ')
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
# On whom: the NPC hacked stands where the enemy does.
hacked=$(since | grep -oE "hacks: player $pid uploads .* on npc [0-9]+" | tail -1 | grep -oE '[0-9]+$' || true)
if [ -n "$hacked" ]; then
  query spot_hacked npc "$hacked" position
  off=$(awk -v a="$spot_hacked" -v b="$enemy" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.1f", sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2) }')
  expect_value "$off" '<=' 5
fi
happened "$(since | grep -cE "hacks: player $pid uploads " || true)" 'hacks through the eyes of a V that walks'
eyes 'on foot' 1.0
wait "$walker" || note "our V's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-past.log" | tail -2 | tr '\n' ' ')"
cmd npc hostile clear
# ---- a sprint with turns ----
$game pilot run tools/pilot/routines/walk-square.pilot >"$out/pilot-square.log" 2>&1 &
walker=$!
# (The last leg walked: 8 m sprints with a turn between each from here.)
begun "$out/pilot-square.log" 'walk ~0 ~0'
eyes 'on foot' 1.2
shotpair pair-optics-sprint
eyes 'on foot' 1.2
wait "$walker" || note "our V's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-square.log" | tail -2 | tr '\n' ' ')"
reject_partner 'optics: our own eyes again'
# ---- into our car and off ----
pmark
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
expect_partner "optics: the look passes through the partner's vehicle" 10
pause 2 # settle: the seat's entry animation ends (no line says it)
eyes seated 1.0
$game pilot run tools/pilot/routines/autodrive.pilot >"$out/pilot-drive.log" 2>&1 &
walker=$!
pause 5 # measure: at speed by then
over=''
for n in 1 2 3 4 5 6 7 8; do
  if psince | grep -q 'optics: our own eyes again'; then
    over=1
    break
  fi
  eyes seated 1.5
  [ "$n" != 1 ] || shotpair pair-optics-drive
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
