# Quickhacks seen by both, side by side (the coordinator, 23:0x): niwaki
# plaza 6 m west, facing north (yaw 0) to the STUFF kiosk ~10 m ahead,
# level and open; Nova and Rook side by side 1.8 m apart, both facing three
# gangers 6.5 m ahead (2.2 m apart) turned towards them, hostile when the
# recording runs; Nova's hack at once, Rook's on the next one 1 s later;
# the recording runs until 3 s after the second effect. A still pair is
# checked (HP_STILLS) before the take. HP4_TEST=1: no take, each hack of
# HP4_HACKS on one standing ganger in turn, a still pair 2 and 4 s after.
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
place=${PLACE:--236.49_306.01_29.55_0}
place=${place//_/ }
nova_hack=${NOVA_HACK:-QuickHack.OverheatLvl1Hack}
rook_hack=${ROOK_HACK:-QuickHack.OverloadLvl1Hack}
still_dir=${HP_STILLS:-}
yaw=$(spot "$place" | awk '{ print $4 }')
back=$(awk -v y="$yaw" 'BEGIN { print y + 180 }')
showcase_session
_hp4_trap=$(trap -p EXIT | sed "s/^trap -- '//; s/' EXIT\$//")
trap 'cmd npc hostile clear >/dev/null 2>&1; cmd npc spawn clear >/dev/null 2>&1; cmd god on >/dev/null 2>&1; pcmd god on >/dev/null 2>&1; '"$_hp4_trap" EXIT
nova_at=$(offset "$place" 0 -0.9)
rook_at=$(offset "$place" 0 0.9)
at "$nova_at"
pat "$rook_at"
mark
# the co-op scaling notice said and gone before anything is filmed
cmd npc hostile
expect 'npc hostile: .* spawning \(true\)' 10
expect 'scaling: npc [0-9]+ .* -> [2-9] players' 30
cmd npc hostile clear
pause 8
cmd god heal
pcmd god heal
cmd god immortal
pcmd god immortal
# "npc spawn 1" puts a ganger 6 m ahead of our V facing as our V does:
# Nova stands 12.5 m out facing back, so each ganger lands 6.5 m from the
# players, turned towards them.
spawn_at() { # LATERAL
  at "$(offset "$place" 12.5 "$1" "$back")"
  cmd npc spawn 1
  expect 'npc spawn: 1 gangers?' 10
}
hack_pilot() { # NAME LATERAL HACK
  local tgt
  tgt=$(offset "$place" 6.5 "$2" | awk '{ printf "%s %s %.2f", $1, $2, $3 + 1.2 }')
  pilot_file "$1" <<P
limit 30
act look $tgt 1
wait 0.3
optional act target view
if tid == 0
  act target nearest 10
end
check tid != 0
act look target 8
wait 0.2
act hack $3
wait 8
P
}
if [ -n "${HP4_TEST:-}" ]; then
  for h in ${HP4_HACKS:-QuickHack.OverheatLvl1Hack QuickHack.OverloadLvl1Hack QuickHack.BrainMeltLvl2Hack QuickHack.CommsNoiseLvl1Hack}; do
    cmd npc spawn clear
    spawn_at 0
    at "$nova_at"
    pause 2
    cmd npc hostile
    cmd npc hostile open
    p=$(hack_pilot "test-${h#QuickHack.}" 0 "$h")
    pilot_bg ours "$p"
    pause 2
    shotpair "hp4-${h#QuickHack.}-2s"
    pause 2
    shotpair "hp4-${h#QuickHack.}-4s"
    wait $! || note "$h: $(grep -E 'FAIL' "$out/pilot-test-${h#QuickHack.}.log" | tail -1)"
    cmd npc hostile clear
    cmd god heal
    mkdir -p "${still_dir:-/tmp/claude-1000/-home-khoa-Documents-perso-tandem/34ce831b-e097-473e-b39f-e18ef11e879c/scratchpad/hp4}"
    cp "$out"/hp4-"${h#QuickHack.}"-*.png "${still_dir:-/tmp/claude-1000/-home-khoa-Documents-perso-tandem/34ce831b-e097-473e-b39f-e18ef11e879c/scratchpad/hp4}"/ 2>/dev/null || true
  done
  cmd npc spawn clear
  exit 0
fi
for lat in -2.2 0 2.2; do spawn_at "$lat"; done
at "$nova_at"
pat "$rook_at"
pause 2
nova_pilot=$(hack_pilot nova-hack 0 "$nova_hack")
rook_pilot=$(hack_pilot rook-hack 2.2 "$rook_hack")
cmd god heal
pcmd god heal
if [ -n "$still_dir" ]; then
  shotpair hp4-still
  cp "$out"/hp4-still*.png "$still_dir"/ 2>/dev/null || true
  rm -f "$still_dir/hp4.go" "$still_dir/hp4.stop"
  for _i in $(seq 1 36); do
    [ -f "$still_dir/hp4.go" ] && break
    [ -f "$still_dir/hp4.stop" ] && fail "the still refused the framing"
    sleep 5
  done
fi
rec_start ours partner
mark
pmark
cmd npc hostile
cmd npc hostile open
pilot_bg ours "$nova_pilot"
nova=$!
expect_partner 'hacks: player 1 uploads QuickHack\.[A-Za-z0-9]+ on npc [0-9]+ \(.* shown on its proxy\)' 10
pause 1
pilot_bg partner "$rook_pilot"
rook=$!
expect_partner "hacks: our upload of $rook_hack on proxy [0-9]+ sent to the host" 12
expect "hacks: player [0-9]+ uploads $rook_hack on npc [0-9]+ \\(" 10
# the upload takes its time before the effect: ${HP4_TAIL:-6} s covers it and 3 s more
pause "${HP4_TAIL:-6}"
rec_stop
wait "$rook" || note "rook's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-partner-rook-hack.log" | tail -2 | tr '\n' ' ')"
wait "$nova" || note "nova's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-nova-hack.log" | tail -2 | tr '\n' ' ')"
cmd npc hostile clear
cmd npc spawn clear
cmd god on
pcmd god on
cmd god heal
pcmd god heal
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
