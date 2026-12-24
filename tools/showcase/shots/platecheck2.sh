# local check (not for the branch, #1070): the partner's nameplate on Nova's screen: seated in our car (camera medium standing, driving; first person), on foot, in its own car
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
showcase_session
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
[ -n "$pid" ] || {
  query plist players
  pid=$(grep -oE '^[0-9]+' <<<"$plist" | head -1)
}
note "the partner is player $pid"
plate() { # LABEL: the plate's query, its path, a still
  local v p
  query v nameplate player "$pid"
  query p nameplate path player "$pid"
  note "plate $1: path $p; $v"
  shot "plate-$1"
}
at "${PLACE:-kabuki-east-road}"
cmd test give Items.Preset_Lexington_Default
pcmd test give Items.Preset_Lexington_Default
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
mark
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 10
pause 3
cmd vehicle camera medium
expect 'vehicle camera: ' 5
pause 2
plate seated-medium-standing
note "anchor lines: $(since | grep -E 'anchored by the engine' | tail -3 | cut -c30-220 | tr '\n' '|')"
drive=$(printf 'limit 40\nneeds veh == 1\nact autodrive on\nuntil auto == 1 timeout 5\nwait 14\noptional act autodrive off\n' | pilot_file drive)
pilot_bg ours "$drive"
driver=$!
pause 6
grep -q FAIL "$out/pilot-drive.log" && note "autodrive: $(grep FAIL "$out/pilot-drive.log" | tail -1)"
plate seated-medium-driving
cmd vehicle camera fpp
pause 2
plate seated-fpp-driving
wait "$driver" || true
pause 3
plate seated-fpp-standing
mark
pcmd vehicle unride
expect_partner 'player [0-9]+: on foot|vehicle ride: out' 30
query pos position
read -r px py pz pyaw <<<"$pos"
ahead=$(awk -v x="$px" -v y="$py" -v z="$pz" -v w="$pyaw" 'BEGIN { r = w * atan2(0, -1) / 180; printf "%.2f %.2f %.2f %.0f", x - 8 * sin(r), y + 8 * cos(r), z + 0.5, w + 180 }')
pat "$ahead"
pause 3
plate onfoot-fpp
cmd vehicle camera medium
pause 2
plate onfoot-medium
take_car partner
pause 3
plate partner-own-car-medium
cmd vehicle camera fpp
pause 2
plate partner-own-car-fpp
note "anchor lines: $(since | grep -E 'anchored by|nameplate' | tail -6 | cut -c30-220 | tr '\n' '|')"
