# local look (not for the branch, open list 4): the driver's puppet beside us on the passenger's game, at rest and driving: Rook looks left at Nova
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
showcase_session
at "${PLACE:-kabuki-east-road}"
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 10
pause 4
cmd vehicle camera fpp
pcmd vehicle camera fpp
look=$(printf 'limit 10\nstick right -0.7 0 0.5\nwait 0.5\n' | pilot_file rook-look)
pgame pilot run "$look" >"$out/pilot-rook-look.log" 2>&1 || true
pause 2
pcmd vehicle ride watch
pause 3
pshot seatlook-rest-1
pause 2
pshot seatlook-rest-2
pcmd vehicle ride watch
drive=$(printf 'limit 60\nneeds veh == 1\nact autodrive on\nuntil auto == 1 timeout 5\nwait 30\noptional act autodrive off\n' | pilot_file drive)
pilot_bg ours "$drive"
driver=$!
pause 6
grep -q FAIL "$out/pilot-drive.log" && note "autodrive: $(grep FAIL "$out/pilot-drive.log" | tail -1)"
rec_start partner
pause 4
pshot seatlook-drive-1
pause 3
pshot seatlook-drive-2
pause 3
rec_stop
pause 4
pshot seatlook-drive-3
pcmd vehicle ride watch
wait "$driver" || true
pause 3
pshot seatlook-stopped
pcmd vehicle ride watch
mkdir -p /tmp/claude-1000/-home-khoa-Documents-perso-tandem/34ce831b-e097-473e-b39f-e18ef11e879c/scratchpad/seatlook
cp "$out"/seatlook-*.png /tmp/claude-1000/-home-khoa-Documents-perso-tandem/34ce831b-e097-473e-b39f-e18ef11e879c/scratchpad/seatlook/ 2>/dev/null || true
note "seat lines: $(psince | grep -E 'ride watch: (a seated|player 1 in)' | tail -6 | cut -c40-330 | tr '\n' '|')"
