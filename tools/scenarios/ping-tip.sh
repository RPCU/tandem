# The ping key's hint: shown in a quiet moment beside a partner, gone after its 12 s, then never again (ping_tip off in tandem.ini)
# shellcheck shell=bash disable=SC2317
ensure host
at test-field
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode mirror --body female
expect 'joined \(player [0-9]+' 20
expect 'puppet [0-9]+: controller handed to the engine' 30
# The test roles have it off: owed again, as for a new player.
mark
cmd coop set ping_tip on
expect "tips: the ping key's hint shown" 15
happened "$(since | grep -c 'setting: ping_tip = on' || true)" 'hint owed again to a player beside a partner'
# To look at: the game's hint bar, the key's own glyph, the text whole.
shot ping-tip
expect "tips: the ping key's hint gone" 15
expect 'tips: the ping key is known \(ping_tip = off\)' 5
mark
pause 20 # past the calm it would need to show again
reject "tips: the ping key's hint shown"
reject 'watchdog: game thread silent'
