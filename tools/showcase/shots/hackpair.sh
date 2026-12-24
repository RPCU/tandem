# Quickhacks seen by both (6 to 8 s kept, split then single): by day, side by side, Nova quickhacks a ganger (Overheat) while Rook watches from behind it, the upload shown on Rook's game as Nova's; then Nova turns to Rook, who quickhacks a second ganger (Short Circuit), its upload run by Nova's game, the ganger's owner; both screens recorded at once
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# A two-game check as well as a take: each upload expects what
# hacks-upload expects of its owner and of the other game.
# SHOWCASE_SCAN=1: Nova's hack by the scanner as a player does it (LB held
# is Tab, RB the key that uploads the hack the scanner's menu selected:
# SHOWCASE_HACK_KEY, f); else the pilot's hack, the game's own upload on
# the target (Pilot.reds Hack). The partner's indicator of an upload shows
# while the two are linked: link = auto (the default), never link=ask here.
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
place=${PLACE:-kabuki-east-road}
nova_hack=${NOVA_HACK:-QuickHack.OverheatLvl1Hack}
rook_hack=${ROOK_HACK:-QuickHack.OverloadLvl1Hack}
showcase_session
yaw=$(spot "$place" | awk '{ print $4 }')
# Ganger A 6 m ahead of Nova ("npc spawn" spawns 6 m ahead of our V);
# ganger B 6 m beyond Rook's spot, behind Nova's right (a yaw grows to the
# left: 146 degrees less faces from the spot through Rook's), spawned from
# Rook's spot facing that way.
mark
at "$place"
pause 1
cmd npc spawn 1
expect 'npc spawn: 1 gangers?' 10
b_from=$(offset "$place" -3 2)
b_yaw=$(awk -v y="$yaw" 'BEGIN { print y - 146 }')
at "$(echo "$b_from" | awk -v y="$b_yaw" '{ print $1, $2, $3, y }')"
pause 1
cmd npc spawn 1
pause 2 # settle: both gangers in the world (no line for the second)
# Nova at the spot facing A; Rook 3 m behind and 2 m to the right, facing
# A too: Nova in the left of Rook's view, the ganger beyond it.
at "$place"
ganger_a=$(offset "$place" 6 0)
rook=$(offset "$place" -3 2)
pat "$(echo "$rook" | awk -v y="$(yaw_to "$rook" "$ganger_a")" '{ print $1, $2, $3, y }')"
cmd test give Items.Preset_Lexington_Default
pcmd test give "${ROOK_GUN:-Items.Preset_Lexington_Default}"
pause 5 # settle: the draws, the gangers standing
# Where Nova looks once its hack has landed: between Rook and ganger B.
turn_to=$(offset "$place" -6 4 | awk '{ printf "%s %s %.2f", $1, $2, $3 + 1.2 }')
if [ "${SHOWCASE_SCAN:-0}" = 1 ]; then
  upload=$(
    cat <<P
hold lb
wait 1.5
press rb 0.2
wait 1.5
release lb
P
  )
else
  upload="act hack $nova_hack"
fi
nova_pilot=$(
  pilot_file nova-hack <<P
limit 40
act target nearest 12
check tid != 0
act look target 1
optional face target tolerance 3 timeout 3
wait 0.5
$upload
wait 6
act look $turn_to 3
wait 8
P
)
rook_pilot=$(
  pilot_file rook-hack <<P
limit 40
act equip weapon
until weapon == 1 timeout 6
wait 9
act target nearest 12
check tid != 0
act look target 1
optional face target tolerance 3 timeout 3
wait 0.5
act hack $rook_hack
wait 6
P
)
rec_start ours partner
pause 1 # lead-in: both standing, the gangers ahead
mark
pmark
PILOT_FLAGS="--keys lb=tab,rb=${SHOWCASE_HACK_KEY:-f}" pilot_bg ours "$nova_pilot"
nova=$!
pilot_bg partner "$rook_pilot"
rook=$!
# Nova's upload, ours to run; Rook's game shows it on its copy of A.
expect_partner 'hacks: player 1 uploads QuickHack\.[A-Za-z0-9]+ on npc [0-9]+ \(.* shown on its proxy\)' 15
# Rook's upload on B, ours to run (the ganger's owner).
expect_partner "hacks: our upload of $rook_hack on proxy [0-9]+ sent to the host" 25
expect "hacks: player [0-9]+ uploads $rook_hack on npc [0-9]+ \\(" 10
wait "$nova" || note "nova's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-nova-hack.log" | tail -2 | tr '\n' ' ')"
wait "$rook" || note "rook's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-partner-rook-hack.log" | tail -2 | tr '\n' ' ')"
pause 2
rec_stop
cmd npc spawn clear
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
