# Shot for the second round (the coordinator, 01:0x; on the build with
# seat-hacks, right after pair-seat-hacks' moving step, same place): Rook
# hacks from the passenger seat while Nova drives off slowly; the panel
# open over the ganger, the ganger burning. Both views recorded.
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
allow_fallback "workspot not entered"
allow_fallback "hit shown by twitch"
showcase_session
_sh_trap=$(trap -p EXIT | sed "s/^trap -- '//; s/' EXIT\$//")
trap 'cmd npc hostile clear >/dev/null 2>&1; '"$_sh_trap" EXIT
place=${PLACE:-kabuki-east-road}
at "${place//_/ }"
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
ride_near
pause 2
await_pvalue pworld = running 15 world
cmd npc hostile puppets in sight
expect 'npc hostile: .* spawning \(true\)' 10
pause 3
pts=$(for d in 30 60; do awk -v x="$cx" -v y="$cy" -v w="$cyaw" -v d="$d" -v s="${SH_SPEED:-5}" 'BEGIN { a = w * atan2(1, 1) / 45; printf "drive %.2f %.2f speed %s within 8 timeout 15\n", x - d * sin(a), y + d * cos(a), s }'; done)
drive=$(
  pilot_file drive <<P
limit 30
needs veh == 1
$pts
P
)
hack=$(
  pilot_file rook-seathack <<P
limit 25
needs veh == 1
act target hostile 60
act look target 12
wait 0.5
hold lb
wait 1.5
act target hostile 60
act look target 12
wait 1
press x 0.1
optional expect hacks: our upload timeout 4
wait ${SH_HOLD:-4}
release lb
wait 1
P
)
rec_start ours partner
pause 1
pilot_bg ours "$drive"
driver=$!
pilot_bg partner "$hack"
rook=$!
pause "${SH_SECS:-10}"
rec_stop
wait "$rook" || note "rook's hack: $(tail -2 "$out/pilot-partner-rook-seathack.log" | tr '\n' ' ')"
wait "$driver" || note "the drive: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -1)"
note "rook hacks: $(psince | grep -E 'hacks: (our upload|the host)' | tail -4 | tr '\n' ' ')"
cmd npc hostile clear
reject_partner 'watchdog: game thread silent'
reject 'watchdog: game thread silent'
