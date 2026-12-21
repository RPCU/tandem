# As a guest: the host's car damaged on our copy the same way (dents, a flat tyre, the windscreen, the bumper off, fire, one explosion), our shot and our V on its gun go to the host, it bails out on the move and its car rolls on, its street car chases us
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instance a)
ensure join
# The host's car hits the street's clutter: a piece of a world node our game
# holds for it keeps its collisions when its node has no filter to put back
# (props.md; 28 placements of one node, 2026-12-21).
allow_fallback "prop held colliding"
peer host --mode drive --body female --car-damage 40 --exit-at 60 --traffic 2 --chase 15 \
  --npc Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
expect 'in the session as player' 30
expect 'copy spawning' 30
expect 'seated in seat_front_left' 30
# Our shot on its car is its game's to apply; its answer is the copy's damage.
cmd wheels shoot
expect "wheels: our shot on player [0-9]+'s car sent to them" 10
expect_peer 'our car: player [0-9]+ hit it for 150, tyre 1 flat' 10
expect 'wheels: vehicle 0x1 of player 1: health 0\.85' 10
# Our V on its gun: the host gives the seat, our aim goes to it.
cmd wheels gun
expect 'wheels: vehicle 1: gunner [0-9]+' 10
expect_peer 'vehicle 0x1: gunner [1-9][0-9]*' 10
pause 3 # settle: our V holds the gun a while, its aim sent, before it lets go (nothing checks the aim)
cmd wheels ungun
expect_peer 'vehicle 0x1: gunner 0 \(free\)' 10
# Its street car chases our V (the host's own AI, the vehicle shared).
expect 'wheels: vehicle 0x[0-9a-f]+ chases player [0-9]+' 30
expect 'wheels: vehicle [0-9]+ chases our V' 10
# Dents, the tyre, the bumper off; then fire; then the game's own explosion, once.
expect_peer 'our car: hit: dents' 40
expect 'wheels: vehicle 0x1 of player 1: health 0\.55.*1 part\(s\) off' 10
# Its panes broken now, or before by the copy's own crash here (the copy
# rolled over: 0 now, the windscreen broken all the same, 2026-12-20).
expect 'wheels: vehicle [^:]+: window 0 broken \([0-9]+ pane\(s\) now, [1-9][0-9]* broken in all\)' 10
shot wheels-guest-dents
expect_peer 'our car burns' 10
expect_peer 'our car blew up' 10
expect 'wheels: vehicle 1 blows up' 10
shot wheels-guest-wreck
# It bails out on the move: the copy rolls on, then stops, a wreck parked.
expect_peer 'out of the car the hard way \(kind 1\)' 30
expect "wheels: player 1's car rolls on with nobody at the wheel" 10
expect 'car left parked' 20
await_report 15 'wheels: our car none .*damaged copies' wheels
reject 'watchdog: game thread silent'
