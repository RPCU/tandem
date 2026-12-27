# Two games, one radio in a car: our V (the host) at the wheel, the partner's V its passenger; the station the partner picks on the radio wheel is the car's on both games, then the one our V picks
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# vehicles.md, "Radio". The passenger's pick was heard on its own game alone
# until 2026-12-26.
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
cmd vehicle radio wheel 4
expect "radio: our car's radio sent: station [0-9]+" 15
pmark
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_(front_right|back_left|back_right)" 10
expect_partner "radio: player 1's car set to the driver's station [0-9]+" 15
# ---- the passenger picks ----
pause 2 # settle: the car plays the driver's station there
mark
pmark
pcmd vehicle radio wheel 7
expect_partner 'radio: our pick told to the driver \(player 1\): station [0-9]+' 5
picked=$(psince | grep -oE 'our pick told to the driver \(player 1\): station [0-9]+' | tail -1 | grep -oE '[0-9]+$')
expect "radio: our car's radio set to our passenger's pick \(player $pid\): station $picked " 5
expect "radio: our car's radio sent: station $picked " 5
happened 1 'picks of a passenger made the car'"'"'s'
# ---- the driver picks: the car's again ----
pause 2 # settle: both cars play it
mark
pmark
cmd vehicle radio wheel 3
expect "radio: our car's radio sent: station [0-9]+" 10
expect_partner "radio: player 1's car set to the driver's station [0-9]+" 10
reject "radio: our car's radio set to our passenger's pick"
pcmd vehicle unride
expect_partner "radio: out of player 1.s car: our pocket radio back" 10
