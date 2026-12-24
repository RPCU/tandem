# Shot 7, retaken (the coordinator, 22:0x): the drive-by from Rook's seat: Nova drives its car at 20 to 30 km/h along the kerb, four gangers on Rook's side 6 to 9 m off fire at the car, Rook leans out and fires at them 6 to 8 s; who falls, falls by Rook's shots; filmed from Rook's eyes (the outside view waits for the floating gun's fix)
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
allow_fallback "hit shown by twitch"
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
for fr in ${GF_SPOTS:-16:6 20:8 25:6 29:8}; do
  f=${fr%:*} r=${fr#*:}
  at "$(awk -v x="$cx" -v y="$cy" -v z="$cz" -v w="$cyaw" -v f="$((f - 12))" -v s="$r" 'BEGIN {
    a = w * atan2(1, 1) / 45; fx = -sin(a); fy = cos(a)
    printf "%.2f %.2f %.2f %s\n", x + f * fx + s * fy, y + f * fy - s * fx, z + 0.3, w }')"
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
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 10
pause 2 # settle: the seat's entry animation over before the draw
await_pvalue pworld = running 15 world
pcmd vehicle camera fpp
pcmd wheels draw
await_pvalue pmode = 2 10 weapons
# Nova: the throttle in short presses held at 6 to 7 m/s (22 to 25 km/h),
# straight on along the kerb.
drive=$(
  pilot_file drive <<P
limit 40
needs veh == 1
repeat 90
  if speed < ${GF_SPEED:-6.5}
    stick left 0 1 0.15
  end
  if speed >= ${GF_SPEED:-6.5}
    wait 0.15
  end
end
stick left 0 -1 1.5
P
)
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
screen_clear partner
rec_start partner
pilot_bg ours "$drive"
driver=$!
pause 1
pilot_bg partner "$shoot"
rook=$!
pause "${GF_SECS:-9}"
rec_stop
wait "$rook" || note "rook's fire: $(grep -E 'FAIL|WARN' "$out/pilot-partner-rook-driveby.log" | tail -2 | tr '\n' ' ')"
wait "$driver" || note "the drive: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -1)"
note "hits and downs: $(since | grep -cE 'npc [0-9]+ (dies|is down|defeated|killed)') on ours, $(psince | grep -cE 'shots: .*hit') shot lines on the partner"
cmd npc hostile clear
pcmd vehicle camera fpp
reject_partner 'watchdog: game thread silent'
reject 'watchdog: game thread silent'
