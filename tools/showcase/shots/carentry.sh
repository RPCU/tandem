# local look (not for the branch): getting in and out at a standstill, the other watching: Rook into Nova's passenger seat by the game's own mount and out; Nova out and in while Rook watches
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
showcase_session
at "${PLACE:-kabuki-east-road}"
take_car
pause 3
query pos position
read -r px py pz _ <<<"$pos"
near=$(awk -v x="$px" -v y="$py" -v z="$pz" 'BEGIN { printf "%.2f %.2f %.2f 0", x + 4, y, z + 0.3 }')
pat "$near"
cmd vehicle camera medium
pause 2
mark
pmark
get_in=$(
  pilot_file rook-in <<P
limit 40
face $px $py $pz tolerance 8 timeout 4
act mount seat_front_right
until veh == 1 timeout 12
wait 4
act exit
until veh == 0 timeout 12
wait 3
P
)
rec_start ours partner
pilot_bg partner "$get_in"
rook=$!
wait "$rook" || note "rook in and out: $(grep -E 'FAIL|WARN' "$out/pilot-partner-rook-in.log" | tail -2 | tr '\n' ' ')"
nova_out=$(
  pilot_file nova-out <<P
limit 40
act exit
until veh == 0 timeout 12
wait 3
act mount
until veh == 1 timeout 12
wait 3
P
)
pilot_bg ours "$nova_out"
nova=$!
wait "$nova" || note "nova out and in: $(grep -E 'FAIL|WARN' "$out/pilot-nova-out.log" | tail -2 | tr '\n' ' ')"
rec_stop
cmd vehicle camera fpp
note "entry lines: $(since | grep -E 'vehicle ride|mount|seat_front_right|reseat|ride:' | tail -6 | cut -c30-200 | tr '\n' '|')"
note "partner entry lines: $(psince | grep -E 'vehicle ride|mount|seat_front_right|ride:' | tail -6 | cut -c30-200 | tr '\n' '|')"
