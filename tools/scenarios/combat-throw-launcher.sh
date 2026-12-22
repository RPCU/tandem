# As the host, a guest's arm launcher round flies on our game from its puppet's left arm, explodes where the real one did, and hurts nobody here
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# combat-coverage.md ("Arm projectile launch system": a copy from the
# puppet's left-hand launcher, `Throw` Launcher). The mock player holds
# Items.ProjectileLauncher in its left hand and names its round,
# Items.ExplosiveDamageRound, as a quick action (kThrowQuick; a real V names
# its installed round and its action); the copy installs that round on the
# puppet's arm, spawns the round's projectile template and flies at the
# quick action's speed (engine/combat.md §13.195).
# To look at: the round leaving the puppet's left arm, its blast 10 m ahead.
ensure host
query before health
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --throw 8 --throw-kind launcher
expect 'puppet [0-9]+: controller handed to the engine' 40
expect_peer 'we throw launcher round [0-9]+ \(Items\.ExplosiveDamageRound\)' 20
expect "throws: player [0-9]+'s round \\(Items\\.ExplosiveDamageRound\\) leaves their puppet's arm, that round installed on it" 10
expect "throws: player [0-9]+'s throw [0-9]+ \\(kind 2\\) flies here" 10
expect_peer 'our round [0-9]+ explodes' 5
expect "throws: player [0-9]+'s throw [0-9]+ ended here \\(0\\)" 10
shot combat-throw-launcher
reject "throws: player [0-9]+'s throw [0-9]+ \\(Items\\.[A-Za-z]+\\) not shown"
reject 'throws: no projectile template'
reject 'refused by player [0-9]+.s puppet.s arm'
reject 'its copy never seen'
reject 'outcomes: [0-9]+ struck by player'
pkill -x tandem-peer
pause 3 # settle: nothing may hurt our V once the guest is gone (health the same)
query after health
expect_changed "$before" "$after" same
query lowest health low
expect_value "$lowest" '>=' "$before"
reject 'watchdog: game thread silent'
