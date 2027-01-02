# A player that goes to another goes and comes with Johnny's glitch, and our own screen glitches as we go: each effect shown, then a real jump, pictures of both
# shellcheck shell=bash disable=SC2317
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male --regroup-answer yes
expect 'joined \(player [0-9]+' 20
pause 3 # settle: its body built and dressed
# The partner's effects, on the spot: gone (the picture at once), back a second later.
cmd glitch partner
shot glitch-gone
expect 'glitch: player [0-9]+ gone from there, Johnny.s way' 5
expect 'glitch: player [0-9]+ comes, Johnny.s way \(johnny_appear_glitch on its body\)' 5
shot glitch-comes
expect 'player [0-9]+: arrived, faded in' 5
# The one on its body alone, for as long as it lasts.
cmd glitch partner johnny_appear_glitch
shot glitch-body
pause 1 # settle: the picture is of the effect under way
shot glitch-body-later
cmd glitch off johnny_appear_glitch
# Our own screen.
cmd glitch ours
expect 'glitch: on our screen, going' 5
shot glitch-screen
pause 2 # settle: over by itself, nothing left on
shot glitch-over
# A real jump: the partner follows our fast travel.
cmd travel
expect 'travel: arrived at .*, offered the others to join' 60
expect 'glitch: player [0-9]+ put [0-9]+ m away: ' 40
expect 'player [0-9]+: arrived, faded in' 10
reject 'watchdog: game thread silent'
