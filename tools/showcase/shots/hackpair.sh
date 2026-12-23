# Quickhacks seen by both (8 to 10 s kept, split): Nova and Rook side by side, 3 m apart, two gangers 12 m ahead and 4 m apart, each in both views the whole shot; Nova quickhacks the left one (Overheat: its fire), 2 s, then Rook the right one (Overload: its sparks); each upload and effect on both screens; both recorded at once
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# A two-game check as well as a take: each upload expects what
# hacks-upload expects of its owner and of the other game. Take 22's
# second hack went to a ganger behind both (in neither view): here both
# gangers are ahead of both players.
# SHOWCASE_SCAN=1: Nova's hack by the scanner as a player does it (LB held
# is Tab, RB the key that uploads the hack the scanner's menu selected:
# SHOWCASE_HACK_KEY, f); else the pilot's hack, the game's own upload on
# the target (Pilot.reds Hack). The partner's indicator of an upload shows
# while the two are linked: link = auto (the default), never link=ask here.
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
source tools/showcase/shots/common.sh
place=${PLACE:-kabuki-east-road}
nova_hack=${NOVA_HACK:-QuickHack.OverheatLvl1Hack}
rook_hack=${ROOK_HACK:-QuickHack.OverloadLvl1Hack}
showcase_session
yaw=$(spot "$place" | awk '{ print $4 }')
# The co-op scaling notice ("enemies near more than one of you are
# tougher") is said once a session, at the first NPC hostile near both
# Vs (Scaling.reds, m_told): said here, off camera, by a ganger made
# hostile near both, then cleared, its 10 s on screen waited out (take 22
# had it mid-shot).
at "$place"
pat "$(offset "$place" 0 3)"
mark
cmd npc hostile
expect 'npc hostile: .* spawning \(true\)' 10
expect 'scaling: npc [0-9]+ .* -> [2-9] players' 30
cmd npc hostile clear
pause 11 # the notice's 10 s on screen, gone before the recording
# Ganger A 12 m ahead and 0.5 m to Nova's left, ganger B 12 m ahead and
# 3.5 m to its right (4 m apart, 0.5 m outside each player's line):
# "npc spawn" puts one 6 m ahead of our V, so Nova stands 6 m short of
# each spot to spawn it.
at "$(offset "$place" 6 -0.5)"
pause 1
cmd npc spawn 1
expect 'npc spawn: 1 gangers?' 10
at "$(offset "$place" 6 3.5)"
pause 1
cmd npc spawn 1
pause 2 # settle: both gangers in the world (no line for the second)
# The players side by side, 3 m apart, facing ahead: both gangers in
# both views (4 m apart at 12 m: some 19 degrees).
at "$place"
pat "$(offset "$place" 0 3)"
cmd test give Items.Preset_Lexington_Default
pcmd test give "${ROOK_GUN:-Items.Preset_Lexington_Default}"
pause 5 # settle: the draws, the gangers standing
a=$(offset "$place" 12 -0.5 | awk '{ printf "%s %s %.2f", $1, $2, $3 + 1.2 }')
b=$(offset "$place" 12 3.5 | awk '{ printf "%s %s %.2f", $1, $2, $3 + 1.2 }')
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
# Each aims at its own ganger and takes what it looks at (the nearest
# within 15 m if the look missed: A is nearer Nova, B nearer Rook).
nova_pilot=$(
  pilot_file nova-hack <<P
limit 40
act look $a 2
wait 0.6
optional act target view
if tid == 0
  act target nearest 15
end
check tid != 0
act look target 12
wait 0.4
$upload
wait 10
P
)
rook_pilot=$(
  pilot_file rook-hack <<P
limit 30
act look $b 2
wait 0.6
optional act target view
if tid == 0
  act target nearest 15
end
check tid != 0
act look target 8
wait 0.4
act hack $rook_hack
wait 6
P
)
rec_start ours partner
pause 2 # lead-in: both standing, both gangers ahead on both screens
mark
pmark
PILOT_FLAGS="--keys lb=tab,rb=${SHOWCASE_HACK_KEY:-f}" pilot_bg ours "$nova_pilot"
nova=$!
# Nova's upload, ours to run; Rook's game shows it on its copy of A.
expect_partner 'hacks: player 1 uploads QuickHack\.[A-Za-z0-9]+ on npc [0-9]+ \(.* shown on its proxy\)' 15
# The upload's bar (some 1.5 s), then 2 s of its effect before Rook's.
pause 3 # (whole seconds: scenario.sh pause; the pilot's start adds some 0.5 s)
pilot_bg partner "$rook_pilot"
rook=$!
# Rook's upload on B, ours to run (the ganger's owner).
expect_partner "hacks: our upload of $rook_hack on proxy [0-9]+ sent to the host" 15
expect "hacks: player [0-9]+ uploads $rook_hack on npc [0-9]+ \\(" 10
wait "$rook" || note "rook's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-partner-rook-hack.log" | tail -2 | tr '\n' ' ')"
wait "$nova" || note "nova's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-nova-hack.log" | tail -2 | tr '\n' ' ')"
rec_stop
# Two different gangers: each upload's npc on Nova's game (the owner).
since | grep -oE 'hacks: player [0-9]+ uploads QuickHack\.[A-Za-z0-9]+ on npc [0-9]+|hacks: our upload of QuickHack\.[A-Za-z0-9]+ on npc [0-9]+' | sort -u | tr '\n' ';' | xargs -0 -I{} note "uploads: {}"
cmd npc spawn clear
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
