# A partner's puppet asked to ragdoll, as a car it touches would do, stays on its feet and ours: never lost, never built again
# shellcheck shell=bash disable=SC2317
# (soak-host and traffic-hack, 2026-12-27: its body lost for 8 s and more, then built
# again.) Red without `NoRagdoll` (PuppetDriving.reds): run once so, to see that a
# ragdoll does what those logs show: the notes below say its marks, the loss and
# vanilla's own ragdoll hit a moment after.
ensure host
at test-field
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --ahead 3 --body female
expect 'joined \(player [0-9]+' 20
expect 'puppet [0-9]+: controller handed to the engine' 30
pause 6 # settle: its look and clothes on, any touch of its coming over
body_stands 'before'
cmd presence ragdoll
expect "presence: player [0-9]+'s puppet asked to ragdoll" 5
pause 2 # settle: a ragdoll would have it on the ground
shot puppet-no-ragdoll
pause 11 # settle: lost for 8 s it is given up, built again 2 s later
since | grep -aE 'puppet [0-9]+: controller (de|at)tached|own hit on [0-9]+ left to their game \(type 0\)|our controller (gone|back)|its body frozen|idle controller alone' |
  tail -8 | while read -r line; do note "$line"; done
reject 'puppet [0-9]+: controller detached'
reject 'our controller gone from its body'
body_stands 'asked to ragdoll'
reject 'watchdog: game thread silent'
