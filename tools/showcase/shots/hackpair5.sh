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
# (the coordinator, 01:0x) Rook in Nova's picture, a quarter of its height
# or more: HP4_ROOK m ahead and to the right of Nova
hp4_rook=${HP4_ROOK:-4,1.6}
# shellcheck disable=SC2086 # (a distance and a side, two words)
rook_at=$(offset "$place" ${hp4_rook//,/ })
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
cmd god on # (92: immortal let the health fall: the red low-health screen)
pcmd god on
# "npc spawn 1" puts a ganger 6 m ahead of our V facing as our V does:
# Nova stands 12.5 m out facing back, so each ganger lands 6.5 m from the
# players, turned towards them.
spawn_at() { # LATERAL
  at "$(offset "$place" "${HP4_OUT:-16}" "$1" "$back")"
  cmd npc spawn 1
  expect 'npc spawn: 1 gangers?' 10
}
hack_pilot() { # NAME LATERAL HACK [near]
  local tgt find="optional act target view" lb1='' lb2=''
  # "near": the nearest ganger, not the view (92, 93: Rook's view found an
  # NPC 1 m off and the hack went to it)
  [ "${4:-}" = near ] && find="optional act target nearest 9 Character.kab_tyger_claws_biker1_ranged1_saratoga_ma"
  # HP4_PANEL=1: the scanner held over the hack, its panel in the picture
  if [ -n "${HP4_PANEL:-}" ]; then
    lb1=$'hold lb\nwait 0.6'
    lb2=$'wait 1.5\nrelease lb'
  fi
  tgt=$(offset "$place" "$(awk -v o="${HP4_OUT:-16}" 'BEGIN { print o - 6 }')" "$2" | awk '{ printf "%s %s %.2f", $1, $2, $3 + 1.2 }')
  pilot_file "$1" <<P
limit 30
act look $tgt 1
wait 0.3
$find
if tid == 0
  act target nearest 14 Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
end
check tid != 0
act look target 8
wait 0.2
$lb1
act hack $3
$lb2
wait 6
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
hp4_lats=${HP4_LATS:--2.2,0,2.2}
for lat in ${hp4_lats//,/ }; do spawn_at "$lat"; done
at "$nova_at"
pat "$rook_at"
pause 2
nova_pilot=$(hack_pilot nova-hack "${HP4_NOVA_LAT:-0}" "$nova_hack")
rook_pilot=$(hack_pilot rook-hack "${HP4_ROOK_LAT:-2.2}" "$rook_hack" near)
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
# (the extra hostile 12 m out brought the fire and the running crowd: HP4_EXTRA=0)
if [ "${HP4_EXTRA:-1}" != 0 ]; then cmd npc hostile; fi
cmd npc hostile open
if [ -n "${HP4_PANEL:-}" ]; then $game pilot run "$nova_pilot" --keys lb=tab >"$out/pilot-nova-hack.log" 2>&1 & else pilot_bg ours "$nova_pilot"; fi
nova=$!
expect_partner 'hacks: player 1 uploads [^ ]+ on npc [0-9]+ \(.* shown on its proxy\)' 10
# 2 to 3 s between the two hacks: first one, then the other
pause "${HP4_GAP:-3}"
if [ -n "${HP4_PANEL:-}" ]; then pgame pilot run "$rook_pilot" --keys lb=tab >"$out/pilot-partner-rook-hack.log" 2>&1 & else pilot_bg partner "$rook_pilot"; fi
rook=$!
expect_partner "hacks: our upload of [^ ]+ on proxy [0-9]+ sent to the host" 12
expect 'hacks: player [0-9]+ uploads [^ ]+ on npc [0-9]+ \(' 10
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
