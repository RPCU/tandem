# Shot 7, retaken again (the coordinator, 22:5x: AutoDrive from a standing start passes its first 25 to 30 m at 0 to 10 m/s in 4 to 5 s; the gangers 8 to 28 m ahead on Rook's side, Rook already aiming, the recording from 1 s before the start to about 6 s after; the same staging for the outside view on the gun fix's build, GF_VIEW=outside). Before (22:0x): the drive-by from Rook's seat: Nova drives its car at 20 to 30 km/h along the kerb, four gangers on Rook's side 6 to 9 m off fire at the car, Rook leans out and fires at them 6 to 8 s; who falls, falls by Rook's shots; filmed from Rook's eyes (the outside view waits for the floating gun's fix)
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
# A failure ends the shot before its cleanup: the hostile gangers then
# shoot until the next take (game a crashed so, 20:52).
_gf_trap=$(trap -p EXIT | sed "s/^trap -- '//; s/' EXIT\$//")
trap 'cmd npc hostile clear >/dev/null 2>&1; '"$_gf_trap" EXIT
at "${PLACE:-kabuki-east-road}"
pcmd test give "${GF_GUN:-Items.Preset_Lexington_Default}"
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
# The car's pose: our V seated faces the way the car does.
# the car still rolls after the mount (carentry2 73: 16 m between the read
# and the next step): wait until it stands, then read our V's pose
for _ in $(seq 1 15); do
  query pa position
  pause 1
  query pb position
  awk -v a="$pa" -v b="$pb" 'BEGIN { split(a, p, " "); split(b, q, " "); exit !(sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) < 0.2) }' && break
done
query car position
read -r cx cy cz cyaw <<<"$car"
note "the car at $cx $cy $cz, yaw $cyaw"
# Our V out, on Rook's side ahead of the car: each "npc hostile puppets"
# puts a ganger 12 m ahead of our V, hostile to the puppets only (Rook),
# not to our V. Four of them F m ahead of the car and R m to its right.
out_pilot=$(
  pilot_file nova-out <<P
limit 20
needs veh == 1
act exit
until veh == 0 timeout 12
P
)
$game pilot run "$out_pilot" >"$out/pilot-nova-out.log" 2>&1 || fail "our V did not leave its car: $(tail -2 "$out/pilot-nova-out.log" | tr '\n' ' ')"
for fr in ${GF_SPOTS:-8:6 14:8 20:6 27:8}; do
  f=${fr%:*} r=${fr#*:}
  # A plain teleport, not "at": a spot over a kerb or a bench never settles
  # (gunfight2 67 failed so); the ganger comes 12 m ahead all the same.
  cmd teleport "$(awk -v x="$cx" -v y="$cy" -v z="$cz" -v w="$cyaw" -v f="$((f - 12))" -v s="$r" 'BEGIN {
    a = w * atan2(1, 1) / 45; fx = -sin(a); fy = cos(a)
    printf "%.2f %.2f %.2f %s\n", x + f * fx + s * fy, y + f * fy - s * fx, z + 0.5, w }')"
  pause 2
  cmd npc hostile puppets
  expect 'npc hostile: .* spawning \(true\)' 10
done
cmd npc hostile open
# Back to the wheel (as take_car: 3.5 m behind the car's door side, the
# game's own mount).
at "$(awk -v x="$cx" -v y="$cy" -v z="$cz" -v w="$cyaw" 'BEGIN {
  a = w * atan2(1, 1) / 45; fx = -sin(a); fy = cos(a)
  printf "%.2f %.2f %.2f %s\n", x - 3 * fy, y + 3 * fx, z + 0.3, w - 90 }')"
$game pilot run tools/pilot/routines/mount-car.pilot >"$out/pilot-remount.log" 2>&1 ||
  fail "our V did not take its car again: $(tail -2 "$out/pilot-remount.log" | tr '\n' ' ')"
await_pvalue pdriver '~' ' seat_front_left ' 15 mounted player 1
# Rook in only now (take 65: seated while our V got out, its game slid it
# to the wheel, seat_front_left, and our V's mount was refused, seat taken).
ride_near
pause 2 # settle: the seat's entry animation over before the draw
await_pvalue pworld = running 15 world
pcmd vehicle camera fpp
pcmd wheels draw
await_pvalue pmode = 2 10 weapons
# Nova: the game's AutoDrive from the standing start, or (GF_DRIVE_MODE=keys,
# #1116: the pilot's drive on W S A D) a steady GF_SPEED toward points
# along the car's heading.
if [ "${GF_DRIVE_MODE:-auto}" = keys ]; then
  pts=$(for d in 30 60 90; do awk -v x="$cx" -v y="$cy" -v w="$cyaw" -v d="$d" -v s="${GF_SPEED:-7}" 'BEGIN { a = w * atan2(1, 1) / 45; printf "drive %.2f %.2f speed %s within 6 timeout 15\n", x - d * sin(a), y + d * cos(a), s }'; done)
  drive=$(
    pilot_file drive <<P
limit 40
needs veh == 1
$pts
P
  )
else
  drive=$(
    pilot_file drive <<P
limit 40
needs veh == 1
act autodrive on
until auto == 1 timeout 5
wait ${GF_DRIVE:-9}
optional act autodrive off
P
  )
fi
# Rook: each ganger in reach in turn, the view on it, bursts of the pad's
# trigger (as shoot-seated), until none is left or the time is up.
shoot=$(
  pilot_file rook-driveby <<P
limit 30
needs veh == 1
wait 1
repeat 8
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
end
P
)
if [ "${GF_VIEW:-seat}" = outside ]; then cmd vehicle camera "${SHOWCASE_CAM:-medium}"; fi
# Nova's camera turned round the car to Rook's side (the coordinator, 00:0x:
# Rook's hand, gun and arm seen from outside while he aims and fires), a
# still pair of each, checked (HP_STILLS: gf.go / gf.stop) before filming.
if [ "${GF_VIEW:-seat}" = outside ] && [ -n "${GF_ORBIT:-}" ]; then
  orbit=$(
    pilot_file nova-orbit <<P
limit 10
stick right $GF_ORBIT 0
wait ${GF_ORBIT_SECS:-1.0}
stick right 0 0
wait 0.5
P
  )
  $game pilot run "$orbit" >"$out/pilot-nova-orbit.log" 2>&1 || note "orbit: $(tail -1 "$out/pilot-nova-orbit.log")"
  aim1=$(
    pilot_file rook-aim1 <<P
limit 15
needs veh == 1
optional act target hostile 25 $ganger
optional act look target 0.4
wait 2
trigger rt 1 0.3
optional act look target 0.4
trigger rt 1 0.3
wait 1
P
  )
  pilot_bg partner "$aim1"
  pause 1
  shotpair gf-side-aim
  pause 1
  shotpair gf-side-fire
  wait $! || true
  if [ -n "${HP_STILLS:-}" ]; then
    cp "$out"/gf-side-*.png "$HP_STILLS"/ 2>/dev/null || true
    rm -f "$HP_STILLS/gf.go" "$HP_STILLS/gf.stop"
    for _i in $(seq 1 36); do
      [ -f "$HP_STILLS/gf.go" ] && break
      [ -f "$HP_STILLS/gf.stop" ] && fail "the still refused the framing"
      sleep 5
    done
  fi
fi
screen_clear partner
pilot_bg partner "$shoot"
rook=$!
pause 2 # Rook aiming before the start
if [ "${GF_VIEW:-seat}" = outside ]; then rec_start ours partner; else rec_start partner; fi
pause 1
pilot_bg ours "$drive"
driver=$!
pause "${GF_SECS:-6}"
rec_stop
wait "$rook" || note "rook's fire: $(grep -E 'FAIL|WARN' "$out/pilot-partner-rook-driveby.log" | tail -2 | tr '\n' ' ')"
wait "$driver" || note "the drive: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -1)"
note "hits and downs: $(since | grep -cE 'npc [0-9]+ (dies|is down|defeated|killed)') on ours, $(psince | grep -cE 'shots: .*hit') shot lines on the partner"
cmd npc hostile clear
pcmd vehicle camera fpp
reject_partner 'watchdog: game thread silent'
reject 'watchdog: game thread silent'
