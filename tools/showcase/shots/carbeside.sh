# local measure (not for the branch): our car on AutoDrive beside the partner driving its own car, 10-20 m: is its copy steady on our screen
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
secs=${RM_SECS:-30}
showcase_session
at "${PLACE:-kabuki-east-road}"
cmd test give Items.Preset_Lexington_Default
pcmd test give Items.Preset_Lexington_Default
pat "$(offset "${PLACE:-kabuki-east-road}" -12 4)"
take_car partner
take_car
pause 3
cmd vehicle camera fpp
query pos position
pquery ppos position
note "beside: our V at $pos, the partner at $ppos"
auto=$(printf 'limit %d\nneeds veh == 1\nact autodrive on\nuntil auto == 1 timeout 5\nwait %d\noptional act autodrive off\n' $((secs + 30)) $((secs + 6)))
rdrive=$(pilot_file rook-drive <<<"$auto")
ndrive=$(pilot_file nova-drive <<<"$auto")
pilot_bg partner "$rdrive"
rook=$!
pause 2
pilot_bg ours "$ndrive"
nova=$!
pause 4
grep -q FAIL "$out/pilot-partner-rook-drive.log" && note "rook's autodrive: $(grep FAIL "$out/pilot-partner-rook-drive.log" | tail -1)"
grep -q FAIL "$out/pilot-nova-drive.log" && note "nova's autodrive: $(grep FAIL "$out/pilot-nova-drive.log" | tail -1)"
cmd vehicle ride watch
pcmd vehicle ride watch
cmd vehicle moves
note "measure: start $(date +%T.%3N)"
for i in 1 2 3; do
  query pos position
  pquery ppos position
  note "gap $i: ours $pos, partner $ppos"
  pause 3
done
rec_start ours
pause 10
rec_stop
for i in 4 5; do
  query pos position
  pquery ppos position
  note "gap $i: ours $pos, partner $ppos"
  pause 3
done
note "measure: end $(date +%T.%3N)"
cmd vehicle ride watch
pcmd vehicle ride watch
cmd vehicle moves
pcmd vehicle moves
cmd perf
pcmd perf
wait "$nova" || true
wait "$rook" || true
