# Shot 7, the outside drive-by's last try (the coordinator, 00:2x): another
# street, 2 gangers 15 to 20 m off, neutral until the car already moves at
# 8 to 12 m/s, the recording started before they turn hostile, 4 good
# seconds before the car burns. Seen from Nova's camera turned round to
# Rook's side (gunfight3 86's orbit).
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
allow_fallback "hit shown by twitch"
allow_fallback "workspot not entered"
ganger=Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
showcase_session
_gf_trap=$(trap -p EXIT | sed "s/^trap -- '//; s/' EXIT\$//")
trap 'cmd npc spawn clear >/dev/null 2>&1; cmd npc hostile clear >/dev/null 2>&1; '"$_gf_trap" EXIT
place=${PLACE:-kabuki-east-road}
at "${place//_/ }"
pcmd test give "${GF_GUN:-Items.Preset_Lexington_Default}"
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
for _ in $(seq 1 15); do
  query pa position
  pause 1
  query pb position
  awk -v a="$pa" -v b="$pb" 'BEGIN { split(a, p, " "); split(b, q, " "); exit !(sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) < 0.2) }' && break
done
query car position
read -r cx cy cz cyaw <<<"$car"
note "the car at $cx $cy $cz, yaw $cyaw"
out_pilot=$(
  pilot_file nova-out <<P
limit 20
needs veh == 1
act exit
until veh == 0 timeout 12
P
)
$game pilot run "$out_pilot" >"$out/pilot-nova-out.log" 2>&1 || fail "our V did not leave its car: $(tail -2 "$out/pilot-nova-out.log" | tr '\n' ' ')"
# Each ganger F m ahead of the car and R m to its right, facing the road
# ("npc spawn 1": 6 m ahead of our V, facing as it does): our V stands
# 6 m farther out, turned toward the road (the car's yaw + 90).
if [ -n "${GF_GANGERS:-}" ]; then
  # Fixed ganger spots X_Y_Z_YAW (a4849's ground reads): each ganger at X Y,
  # facing YAW; our V 6 m behind it, facing the same way.
  for g in ${GF_GANGERS//,/ }; do
    read -r gx gy gz gw <<<"${g//_/ }"
    cmd teleport "$(awk -v x="$gx" -v y="$gy" -v z="$gz" -v w="$gw" 'BEGIN {
      a = w * atan2(1, 1) / 45; printf "%.2f %.2f %.2f %s\n", x + 6 * sin(a), y - 6 * cos(a), z + 0.5, w }')"
    pause 2
    cmd npc spawn 1
    expect 'npc spawn: 1 gangers ahead' 10
  done
else
  for fr in ${GF_SPOTS:-35:12 50:12}; do
    f=${fr%:*} r=${fr#*:}
    cmd teleport "$(awk -v x="$cx" -v y="$cy" -v z="$cz" -v w="$cyaw" -v f="$f" -v s="$((r + 6))" 'BEGIN {
    a = w * atan2(1, 1) / 45; fx = -sin(a); fy = cos(a)
    printf "%.2f %.2f %.2f %s\n", x + f * fx + s * fy, y + f * fy - s * fx, z + 0.5, w + 90 }')"
    pause 2
    cmd npc spawn 1
    expect 'npc spawn: 1 gangers ahead' 10
  done
fi
at "$(awk -v x="$cx" -v y="$cy" -v z="$cz" -v w="$cyaw" 'BEGIN {
  a = w * atan2(1, 1) / 45; fx = -sin(a); fy = cos(a)
  printf "%.2f %.2f %.2f %s\n", x - 3 * fy, y + 3 * fx, z + 0.3, w - 90 }')"
$game pilot run tools/pilot/routines/mount-car.pilot >"$out/pilot-remount.log" 2>&1 ||
  fail "our V did not take its car again: $(tail -2 "$out/pilot-remount.log" | tr '\n' ' ')"
await_pvalue pdriver '~' ' seat_front_left ' 15 mounted player 1
ride_near
pause 2
await_pvalue pworld = running 15 world
pcmd vehicle camera fpp
pcmd wheels draw
await_pvalue pmode = 2 10 weapons
if [ -n "${GF_GOALS:-}" ]; then
  pts=$(for g in ${GF_GOALS//,/ }; do printf 'drive %s speed %s within 8 timeout 15\n' "${g//_/ }" "${GF_SPEED:-10}"; done)
else
  pts=$(for d in 40 80 120; do awk -v x="$cx" -v y="$cy" -v w="$cyaw" -v d="$d" -v s="${GF_SPEED:-10}" 'BEGIN { a = w * atan2(1, 1) / 45; printf "drive %.2f %.2f speed %s within 8 timeout 15\n", x - d * sin(a), y + d * cos(a), s }'; done)
fi
drive=$(
  pilot_file drive <<P
limit 40
needs veh == 1
$pts
P
)
shoot=$(
  pilot_file rook-driveby <<P
limit 30
needs veh == 1
repeat 40
  optional act target hostile 25 $ganger
  if tid != 0
    repeat 6
      if tdead == 0
        optional act look target 0.4
        trigger rt 1 0.2
        wait 0.3
      end
    end
  end
  wait 0.2
end
P
)
cmd vehicle camera "${GF_CAM:-close}"
orbit=$(
  pilot_file nova-orbit <<P
limit 10
stick right ${GF_ORBIT:--0.8} 0
wait ${GF_ORBIT_SECS:-2.2}
stick right 0 0
wait 0.5
P
)
$game pilot run "$orbit" >"$out/pilot-nova-orbit.log" 2>&1 || note "orbit: $(tail -1 "$out/pilot-nova-orbit.log")"
screen_clear partner
pilot_bg partner "$shoot"
rook=$!
rec_start ours partner
pause 1
pilot_bg ours "$drive"
driver=$!
# Hostile only now, the car moving: the test ganger nearest Rook's puppet,
# again a second later, and once more when the second is the nearer.
pause 2
cmd npc attitude hostile
pause 1
cmd npc attitude hostile
pause 2
cmd npc attitude hostile
pause "${GF_TAIL:-3}"
rec_stop
note "attitudes: $(since | grep -E 'npc attitude: ' | tr '\n' ' ')"
wait "$rook" || note "rook's fire: $(grep -E 'FAIL|WARN' "$out/pilot-partner-rook-driveby.log" | tail -2 | tr '\n' ' ')"
wait "$driver" || note "the drive: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -1)"
note "hits and downs: $(since | grep -cE 'npc [0-9]+ (dies|is down|defeated|killed)') on ours, $(psince | grep -cE 'shots: .*hit') shot lines on the partner"
cmd npc spawn clear
cmd npc hostile clear
pcmd vehicle camera fpp
cmd vehicle camera fpp
reject_partner 'watchdog: game thread silent'
reject 'watchdog: game thread silent'
