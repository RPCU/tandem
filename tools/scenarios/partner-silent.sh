# As host: the mock player in its pause menu for a while is never said silent; its connection cut without a goodbye, its entry says "Waiting for signal..." before the timeout takes its body away
# shellcheck shell=bash disable=SC2317
ensure host
address=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
peer join "$address:27450" --mode front --body female --name Panam --menu-at 5 --vanish-at 30
expect 'joined \(player [0-9]+' 20
expect 'puppet [0-9]+: controller handed to the engine' 30
expect 'hud: player [0-9]+ "Panam" health [0-9]+ % status menu \[In a menu\]' 20
# A partner whose connection answers is never said silent, whatever it does.
reject 'player [0-9]+ silent: nothing'
mark
expect_peer 'vanishing \(--vanish-at\)' 40
expect 'player [0-9]+ silent: nothing from its connection for 3 s' 6
expect 'hud: player [0-9]+ "Panam" health [0-9]+ % status silent \[Waiting for signal\.\.\.\]' 5
shot partner-silent
expect 'player [0-9]+ away: silent past the timeout' 10
reject 'watchdog: game thread silent'
