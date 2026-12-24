# As host: the mock player behind a loading screen for 5 s: its entry says "Loading", then nothing
# shellcheck shell=bash disable=SC2317,SC2154
ensure host
address=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
peer join "$address:27450" --mode front --body female --name Panam --loading-at 12
expect 'joined \(player [0-9]+' 20
expect 'puppet [0-9]+: controller handed to the engine' 30
expect_peer 'our V: .*behind a loading screen' 30
happened "$(tail -n +$((peer_mark + 1)) "$peer_log" | grep -cE 'our V: .*behind a loading screen' || true)" 'poses of the partner behind a loading screen'
expect 'hud: player [0-9]+ "Panam" health [0-9]+ % status loading \[Loading\]' 5
shot partner-loading
expect 'hud: player [0-9]+ "Panam" health [0-9]+ % status up' 15
reject 'watchdog: game thread silent'
