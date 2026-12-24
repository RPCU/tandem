# Our V goes down with the game's own Trade prompt on screen: the prompt is not drawn while V is down, and prompts are drawn again once it is up
# shellcheck shell=bash disable=SC2317,SC2154
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode mirror --offset 1.2,0,0 --body female
expect 'joined \(player [0-9]+' 20
expect 'puppet [0-9]+: controller handed to the engine' 30
await_puppet
cmd revive fresh
expect 'revive fresh: no recent revive' 5
cmd prompts face
expect 'prompts: trade shown on tandem-peer by the game' 15
query path prompt
expect_value "$path" '~' '^game shown layer on active true shown true choice trade '
# To look at: "[F] Trade" on the partner.
shot revive-prompts-up
cmd revive down
expect 'revive: our V is down' 10
expect "revive: the game.s prompts not drawn while our V is down" 5
expect "revive: a prompt of the game.s kept off the screen, our V is down" 5
happened 1 'prompt offered to a downed V'
pause 2 # settle: V on the ground before the picture
# To look at: no key prompt in the middle of the screen.
shot revive-prompts-down
cmd revive fresh
expect "revive: the game.s prompts drawn again" 10
pause 4 # settle: V has stood up
cmd prompts face
expect 'prompts face: our V [0-9.]+ m from player [0-9]+.s puppet' 5
pause 2 # settle: the prompt drawn before the picture
# To look at: "[F] Trade" again.
shot revive-prompts-after
query health health
expect_value "$health" '>' 0
reject 'watchdog: game thread silent'
