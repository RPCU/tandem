# Shot 7 (split screen or Nova's alone): a ganger 12 m off by day; Nova quickhacks it (its upload bar on Nova's screen, the upload shown on the ganger on Rook's), Rook shoots it down beside Nova; both recorded at once
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# SHOWCASE_SCAN=1: by the scanner as a player does it, the pilot's keys
# (LB held is Tab, the game's scanner; RB is SHOWCASE_HACK_KEY, the key that
# uploads the quickhack the scanner's menu has selected); else the pilot's
# hack, the game's own upload of HACK on the target (Pilot.reds Hack).
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
allow_fallback "hit shown by twitch"
place=${PLACE:-kabuki-east-road}
hack=${HACK:-QuickHack.OverloadLvl1Hack}
showcase_session
at "$place"
# Rook ahead and to Nova's right, in the front third of Nova's view.
pat "$(offset "$place" 3.0 1.8)"
cmd test give Items.Preset_Lexington_Default
pcmd test give "${ROOK_GUN:-Items.Preset_Carnage_Default}"
pause 5 # settle: the first draw's equip animation
mark
cmd npc hostile
expect 'npc hostile: .* spawning \(true\)' 10
pause 2 # settle: spawned before its stats change
cmd npc hostile open
gun=Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
if [ "${SHOWCASE_SCAN:-0}" = 1 ]; then
  upload=$(
    cat <<P
hold lb
wait 5
press rb 0.2
wait 1.5
release lb
P
  )
else
  upload="act hack $hack"
fi
nova_hack=$(
  pilot_file nova-hack <<P
limit 50
act target hostile 40 $gun
check tid != 0
act look target 1
optional face target tolerance 3 timeout 3
wait 0.5
$upload
wait 6
P
)
rook_fire=$(
  pilot_file rook-fire <<P
limit 60
act target proxy
check tid != 0
act equip weapon
until weapon == 1 timeout 6
wait 3
repeat 10
  optional act target proxy
  optional act look target 1
  optional face target tolerance 4 timeout 2
  trigger rt 1 0.25
  wait 0.6
end
P
)
rec_start ours partner
pause 1 # lead-in: both Vs standing, the ganger ahead
mark
pmark
PILOT_FLAGS="--keys lb=tab,rb=${SHOWCASE_HACK_KEY:-f}" pilot_bg ours "$nova_hack"
nova=$!
pilot_bg partner "$rook_fire"
rook=$!
# local: stills while the scanner is held
for i in 1 2 3 4 5; do
  pause 1
  shot hackfight-scan-$i
done
expect_partner 'hacks: player 1 uploads QuickHack\.[A-Za-z0-9]+ on npc [0-9]+ \(.* shown on its proxy\)' 15
wait "$nova" || note "nova's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-nova-hack.log" | tail -2 | tr '\n' ' ')"
wait "$rook" || true
pause 2
rec_stop
cmd npc hostile clear
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
