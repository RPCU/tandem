# An NPC of our world seated where a partner's puppet sits (as the host's scene seats its companion): the puppet gives the seat up, seated elsewhere or hidden
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --vehicle Vehicle.v_standard25_mahir_supron_player --seat seat_front_right --body female --drive-seconds 40
expect 'copy spawning' 30
expect 'seated in seat_front_right' 30
pause 2 # its seat checked once: a copy spawned far off seats it again (our V took its seat between, 2026-12-20)
cmd vehicle ride
expect "vehicle ride: in player [0-9]+'s car, seat seat_back_(left|right)" 10
cmd ride npc into seat_front_right
expect 'ride npc: Character.Panam spawning' 10
expect 'ride npc: seated in seat_front_right of our vehicle' 15
expect 'player [0-9]+: its seat seat_front_right is wanted here \(reserved, or someone mounted in it\): given up' 10
expect "player [0-9]+: (seated in seat_back_(left|right) \(theirs, seat_front_right, is taken here\)|no free seat in player [0-9]+'s vehicle here, hidden until one frees)" 10
pause 3 # settle: given up once, not again
reject 'player [0-9]+: its seat seat_back_(left|right) is wanted here'
cmd vehicle unride
expect 'vehicle ride: out' 10
