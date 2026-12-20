# V rides in a player's car and picks another station on the radio wheel: the car keeps V's pick, nothing sets it back or gives up
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --body female --radio radio_station_09_downtempo
expect 'copy spawning' 30
expect 'seated in seat_front_left' 30
cmd vehicle ride
expect 'vehicle ride: in player [0-9]+' 10
expect "radio: player [0-9]+'s car set to the driver's station 4 \(radio_station_09_downtempo\)" 10
pause 2 # settle: the car plays the driver's station
cmd vehicle radio wheel 3
expect 'vehicle radio wheel: station [0-9]+ asked' 10
expect "radio: player [0-9]+'s car changed here to station [0-9]+ .*: ours until the driver changes theirs" 10
pause 4 # settle: nothing sets it back, nothing gives up on it
reject 'radio: player [0-9]+.s car was '
reject 'radio: player [0-9]+.s car stays '
cmd vehicle unride
expect 'radio: out of player [0-9]+.s car: our pocket radio back' 10
