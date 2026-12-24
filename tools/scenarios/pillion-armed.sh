# As a guest getting on the back of the host's bike with a weapon drawn: its hands are empty once seated, a draw there is refused, and on foot again it draws as before
# shellcheck shell=bash disable=SC2317,SC2154
# vehicles.md, "On the back of a bike": the game puts the weapon away as our V
# gets on, our restriction (NoWeapons) comes on once it sits and goes as it
# gets off.
ensure join
peer host --mode drive --drive-radius 4 --drive-speed 0 --drive-seconds 240 --body male --vehicle Vehicle.v_sportbike2_arch_player
expect 'in the session as player' 30
expect 'player 1: seated in seat_front_left' 30
cmd god on
pilot tools/pilot/routines/draw-weapon.pilot
await_value armed '~' '^(Items|<)' 10 held
cmd vehicle ride
expect "vehicle ride: in player 1's car, seat seat_back_left" 10
await_value seat '~' ' seat_back_left ' 15 mounted
await_value vstate = 3 15 vstate
expect 'pillion: our V holds the rider' 15
await_value hands '~' '^none none ' 5 held
shot pillion-armed-seated
mark
cmd wheels draw
expect 'wheels: draw in seat_back_left of vehicle .*no weapons true' 5
expect 'wheels: draw 3 s on ' 10
query hands held
expect_value "$hands" '~' '^none none '
cmd vehicle unride
expect 'pillion: our V lets go' 10
await_value vstate = 0 15 vstate
pilot tools/pilot/routines/draw-weapon.pilot
await_value armed '~' '^(Items|<)' 10 held
happened 1 'seated behind a rider after getting on with a weapon drawn'
cmd god off
reject 'watchdog: game thread silent'
