# Probe, not for the film (adcaf55, 00:1x): Rook a passenger in Nova's car,
# the scanner from the seat and the quickhack panel (seat-scan-probe.pilot
# on Rook's game, lb on tab); Rook's screen at SCANNING-AHEAD,
# SCANNING-NPC and before PANEL-DONE.
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
allow_fallback "workspot not entered"
allow_fallback "hit shown by twitch"
showcase_session
_sp_trap=$(trap -p EXIT | sed "s/^trap -- '//; s/' EXIT\$//")
trap 'cmd npc hostile clear >/dev/null 2>&1; '"$_sp_trap" EXIT
at "${PLACE:-kabuki-east-road}"
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
for _ in $(seq 1 15); do
  query pa position
  pause 1
  query pb position
  awk -v a="$pa" -v b="$pb" 'BEGIN { split(a, p, " "); split(b, q, " "); exit !(sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) < 0.2) }' && break
done
ride_near
pause 2
await_pvalue pworld = running 15 world
cmd god on
pcmd god on
cmd npc hostile puppets in sight
expect 'npc hostile: .* spawning \(true\)' 10
pause 3
probe=${SP_PILOT:-$HOME/.cache/tandem/coord/seat-hacks/seat-scan-probe.pilot}
plog="$out/pilot-partner-seat-scan-probe.log"
pgame pilot run "$probe" --keys lb=tab >"$plog" 2>&1 &
pp=$!
for m in SCANNING-AHEAD SCANNING-NPC; do
  for _ in $(seq 1 120); do
    grep -q "$m" "$plog" && break
    kill -0 "$pp" 2>/dev/null || break
    sleep 0.25
  done
  pgame shot "sp-${m,,}" >/dev/null || note "no picture at $m"
done
# Before PANEL-DONE: after the third accept's wait (each "expect … timeout 4").
for _ in $(seq 1 120); do
  [ "$(grep -c 'press x\|hacks:' "$plog")" -ge 3 ] && break
  grep -q PANEL-DONE "$plog" && break
  kill -0 "$pp" 2>/dev/null || break
  sleep 0.25
done
pgame shot sp-panel >/dev/null || note "no picture at the panel"
wait "$pp" || note "probe pilot: $(tail -3 "$plog" | tr '\n' ' ')"
note "probe pilot tail: $(tail -6 "$plog" | tr '\n' ' ')"
note "rook hacks: $(psince | grep -E 'hacks:|scan|NpcHackState' | tail -8 | tr '\n' ' ')"
psince >"$out/rook-log-probe.txt" 2>/dev/null || true
cp "$cache"/shots/sp-*.png "$out/" 2>/dev/null || true
cmd npc hostile clear
cmd god off
pcmd god off
