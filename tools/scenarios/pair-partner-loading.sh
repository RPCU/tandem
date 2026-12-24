# Two games: the partner fast travels away and back; behind each loading screen its entry on our screen says "Loading", and nothing once it is there
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
ensure host
partner_join
expect 'hud: player [0-9]+ "[^"]+" health [0-9]+ % status up' 30
mark
pmark
pcmd travel
expect_partner 'our V behind a loading screen for the others' 60
expect 'hud: player [0-9]+ "[^"]+" health [0-9]+ % status loading \[Loading\]' 5
shot pair-partner-loading
expect_partner 'our V out of its loading screen for the others' 90
expect 'hud: player [0-9]+ "[^"]+" health [0-9]+ % status up' 10
# Its connection answered all along.
reject 'player [0-9]+ silent: nothing'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
