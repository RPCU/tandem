# Retake of carentry 61 (Rook was put on a crate pile by the road and Nova's exit stood her on the roof: the car summoned into roadside junk): Rook placed 3 m off the car's right side from the car's own heading, on an open road.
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
# the car still rolls after the mount (carentry2 73: 16 m between the read
# and Nova's exit): wait until it stands, then read our V's pose
for _ in $(seq 1 15); do
  query pa position
  pause 1
  query pb position
  awk -v a="$pa" -v b="$pb" 'BEGIN { split(a, p, " "); split(b, q, " "); exit !(sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) < 0.2) }' && break
done
query car position
read -r px py pz pyaw <<<"$car"
# right of the car = (cos yaw, sin yaw); Rook 3 m out and 1 m behind the
# door, facing the car (yaw + 90)
near=$(awk -v x="$px" -v y="$py" -v z="$pz" -v w="$pyaw" 'BEGIN { a = w * atan2(1, 1) / 45; printf "%.2f %.2f %.2f %.1f", x + 3 * cos(a) + 1 * sin(a), y + 3 * sin(a) - 1 * cos(a), z + 0.3, w + 90 }')
pat "$near"
pause 2
pquery rp position
note "car at $car, Rook at $rp"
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
