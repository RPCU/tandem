# Shot 13 (5 to 6 s kept, split screen): Nova shoots an explosive barrel by a wall, Rook beside it; the blast on both screens at once, the barrel gone on both; both screens recorded at once
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
# As pair-devices-barrel (passed 2026-12-21), but the barrel set off as a
# player does: Nova's pilot aims at it ("look X Y Z", the game's look-at)
# and fires; no "device explode". Nova's game runs the barrel (the host's
# devices), its blast said to Rook's copy. Only pair-devices-barrel's
# command path (Rook's request) has passed in game: if this take's lines
# do not come, the shot is not used (and stays out of the reel).
allow_fallback "hit shown by twitch"
showcase_session
at_device DEVICES_AT barrel 10 40
cmd device near barrel
expect 'devices: nearest barrel [0-9a-f]+ [A-Za-z]+ at ' 10
barrel=$(since | grep -oE 'nearest barrel [0-9a-f]+' | tail -1 | cut -d' ' -f3)
read -r bx by bz < <(since | grep -oE 'nearest barrel .*; at \([-0-9.]+, [-0-9.]+, [-0-9.]+\)' | tail -1 | sed -E 's/.*at \(([-0-9.]+), ([-0-9.]+), ([-0-9.]+)\)$/\1 \2 \3/')
note "the barrel: $barrel at $bx $by $bz"
# Nova 12 m from it, facing it; Rook 4 m to Nova's right, also facing it
# (well out of the blast).
query here position
read -r hx hy hz _ <<<"$here"
stand=$(awk -v x="$hx" -v y="$hy" -v z="$hz" -v a="$bx" -v b="$by" 'BEGIN { dx = x - a; dy = y - b; d = sqrt(dx * dx + dy * dy); if (d < 0.1) { dx = 1; dy = 0; d = 1 } printf "%.2f %.2f %.2f\n", a + dx / d * 12, b + dy / d * 12, z }')
at "$stand $(yaw_to "$stand" "$bx $by $bz")"
side=$(awk -v s="$stand" -v a="$bx" -v b="$by" 'BEGIN { split(s, p, " "); dx = a - p[1]; dy = b - p[2]; d = sqrt(dx * dx + dy * dy); printf "%.2f %.2f %.2f\n", p[1] + dy / d * 4, p[2] - dx / d * 4, p[3] }')
pat "$side $(yaw_to "$side" "$bx $by $bz")"
pnear "$barrel" "$barrel"
cmd test give Items.Preset_Lexington_Default
pause 5 # settle: the first draw's equip animation
mark
pmark
fire=$(
  pilot_file nova-barrel <<P
limit 20
act equip weapon
until weapon == 1 timeout 6
act look $bx $by $(awk -v z="$bz" 'BEGIN { print z + 0.5 }') 4
wait 0.8
repeat 4
  trigger rt 1 0.25
  wait 0.5
end
P
)
rec_start ours partner
pause 2 # lead-in: the barrel whole on both
pilot_bg ours "$fire"
wait $! || true
pause 4 # the blast and its smoke on both
rec_stop
# Blown up on both: the same state compared, neither game finds it whole.
compare devices "$barrel"
mark
cmd device near barrel
expect 'devices: (nearest barrel [0-9a-f]+ |no barrel within)' 10
reject "nearest barrel $barrel "
pcmd device near barrel
expect_partner 'devices: (nearest barrel [0-9a-f]+ |no barrel within)' 10
reject_partner "nearest barrel $barrel "
