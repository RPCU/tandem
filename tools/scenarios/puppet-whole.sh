# A partner's puppet laid down by a workspot and up again keeps all there is to see of it: its meshes and what it wears, counted before, in it and after
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-24 (instance a)
# SPOT: another workspot. `base\workspots\common\ground\generic__lie_ground_lean_back__knockdown__01.workspot`
# puts the game's death status on who enters it (research 13.492): a partner's
# puppet lost its clothes, head, arms and gun there (revive-game, 2026-12-24).
# (Its poses are held off it meanwhile: under them the workspot is entered and
# the body stands, which proves nothing of the pose; run 1, 2026-12-24.)
ensure host
at test-field
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --ahead 3 --body female --activity workspot --activity-workspot "${SPOT:-base\workspots\common\ground\generic__lie_ground_lean_right__knockdown__01.workspot}" --activity-at 16 --activity-for 16
expect 'joined \(player [0-9]+' 20
expect 'puppet [0-9]+: controller handed to the engine' 30
pause 5 # settle: its look and clothes on
body_stands 'before'
body_whole
shot puppet-whole-before
expect 'activities: puppet [0-9]+ in workspot' 30
cmd pose pause on
expect "pose pause: player [0-9]+'s poses held off its puppet" 5
pause 4 # settle: it has lain down, what the workspot does to it done
shot puppet-whole-in
body_lies 'in the workspot'
body_kept 'in the workspot'
expect 'activities: player [0-9]+ is busy nothing \(was in a workspot\)' 30
cmd pose pause off
expect "pose pause: player [0-9]+'s poses shown again" 5
pause 4 # settle: it has got up
shot puppet-whole-after
body_stands 'after the workspot'
body_kept 'after the workspot'
reject 'watchdog: game thread silent'
