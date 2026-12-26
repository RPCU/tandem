# Two games, a passenger navigates: our V (the host) at the wheel, the partner aboard places a waypoint; the phone's key takes the offer and our route goes to it, moves with it and ends with it
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# comms.md, decision 4. To look at: pair-follow-waypoint: the game's own route
# (yellow, minimap) to "NAME's waypoint", the hint before it with a real key.
ensure host
partner_join
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_(front_right|back_left|back_right)" 10
pause 2 # settle: the seat's entry animation ends (no line says it)
mark
pcmd comms waypoint 600
expect 'comms: waypoint of .* \(kind [12]\) at ' 10
expect 'follow: the waypoint of .*, aboard our car, offered' 5
shot pair-follow-waypoint-offer
cmd comms follow
expect 'follow: the route goes to ' 5
happened 1 'waypoints of a passenger followed'
pause 2 # settle: the route drawn
shot pair-follow-waypoint
mark
pcmd comms waypoint 900
expect "follow: .*'s waypoint moved, the route with it" 10
reject 'follow: the waypoint of .* offered'
pcmd comms waypoint off
expect 'comms: waypoint of .* gone' 10
pcmd vehicle unride
