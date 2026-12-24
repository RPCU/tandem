# local probe (not for the branch; the coordinator, 22:2x, for a1930b's gun-probe scripts): Rook's gun in its hands as Nova's game draws it: "puppet hands 1" on Nova's game while Rook aims and fires, leaning out of Nova's parked car, on foot, at the wheel of its own car, and on foot with a long gun
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
# shellcheck source=/dev/null
source tools/showcase/shots/chain.sh
allow_fallback "hit shown by twitch"
allow_fallback "workspot not entered"
ganger=Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
showcase_session
_gp_trap=$(trap -p EXIT | sed "s/^trap -- '//; s/' EXIT\$//")
trap 'cmd npc hostile clear >/dev/null 2>&1; '"$_gp_trap" EXIT
at "${PLACE:-kabuki-east-road}"
pcmd test give Items.Preset_Lexington_Default
pause 2
# Rook's aim and fire at the nearest hostile ganger, the view on it.
aim=$(
  pilot_file rook-aim <<P
limit 25
until hostile > 0 timeout 10
act target hostile 40 $ganger
check tid != 0
repeat 10
  optional act look target 0.3
  trigger rt 1 0.2
  wait 0.6
end
P
)
hands() { # LABEL TAG N: Nova's game's report of Rook's hands (player 2), N times 1 s apart while Rook aims and fires (a1930b, 22:2x), a still pair at the second
  pilot_bg partner "$aim"
  local rook=$! k
  pause 3
  mark
  for k in $(seq 1 "$3"); do
    cmd puppet hands 2
    if [ "$k" = 2 ]; then shotpair "gunprobe-$2"; else pause 1; fi
  done
  pause 1
  since | grep -aE 'puppet hands|wheels: player 2.s weapons' | sed "s/^/    $1: /" | cut -c1-600 >>"$out/gunprobe-lines.txt"
  note "$1: $(since | grep -acE 'puppet hands') puppet hands line(s)"
  wait "$rook" || note "$1: rook's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-partner-rook-aim.log" | tail -1)"
}
# 1. Leaning out of Nova's parked car.
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
ride_near
pause 2
cmd vehicle camera medium
# 0. A calm passenger, no weapon drawn (mode 0; a1930b, 23:4x: vanilla may
# have no third-person passenger clip, the hands then at the wheel's height).
await_pvalue pmode = 0 10 weapons
pause 2
mark
cmd puppet hands 2
shotpair gunprobe-calm
cmd puppet hands 2
pause 1
since | grep -aE 'puppet hands|wheels: player 2.s weapons' | sed "s/^/    calm passenger: /" | cut -c1-600 >>"$out/gunprobe-lines.txt"
pcmd wheels draw
await_pvalue pmode = 2 10 weapons
cmd npc hostile puppets
expect 'npc hostile: .* spawning \(true\)' 10
hands "leaning out of nova's car" car 4
cmd npc hostile clear
cmd vehicle camera fpp
everybody_out
# 2. On foot, the pistol.
pause 2
pat "$(offset "${PLACE:-kabuki-east-road}" 0 2.5)"
pcmd test give Items.Preset_Lexington_Default
cmd npc hostile puppets
expect 'npc hostile: .* spawning \(true\)' 10
hands "on foot, pistol" foot 3
cmd npc hostile clear
# 3. Rook at the wheel of its own car, its gun drawn (driver combat).
if [ "${GP_DRIVER:-1}" = 1 ]; then
  take_car partner
  pause 2
  pcmd wheels draw
  await_pvalue pmode '~' '^[12]$' 10 weapons # a driver's combat is mode 1 (gunprobe 70)
  cmd npc hostile puppets
  expect 'npc hostile: .* spawning \(true\)' 10
  hands "rook at the wheel of its car" driver 3
  cmd npc hostile clear
  pexit=$(
    pilot_file rook-exit <<P
limit 20
optional act exit
until veh == 0 timeout 12
P
  )
  pgame pilot run "$pexit" >"$out/pilot-partner-rook-exit.log" 2>&1 || note "rook did not leave its car"
fi
# 4. On foot, a long gun (Ajax).
pat "$(offset "${PLACE:-kabuki-east-road}" 0 2.5)"
pcmd test give Items.Preset_Ajax_Default
pause 2
cmd npc hostile puppets
expect 'npc hostile: .* spawning \(true\)' 10
hands "on foot, long gun" rifle 3
cmd npc hostile clear
cp "$out/gunprobe-lines.txt" /tmp/claude-1000/-home-khoa-Documents-perso-tandem/34ce831b-e097-473e-b39f-e18ef11e879c/scratchpad/gunprobe-lines.txt 2>/dev/null || true
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
