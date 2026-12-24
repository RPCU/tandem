# Our V goes down with a prompt of the game's widget on screen: it is not drawn while V is down, though still offered, and is drawn again once V is up
# shellcheck shell=bash disable=SC2317,SC2154
ensure host
at test-field
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --ahead 3 --body female
expect 'joined \(player [0-9]+' 20
expect 'puppet [0-9]+: controller handed to the engine' 30
await_puppet
cmd revive fresh
expect 'revive fresh: no recent revive' 5
# (A test's "[F] Revive": our own prompts are withdrawn from a V that is down.)
cmd revive prompt on
expect 'revive prompt: \(test\) a prompt on screen' 5
pause 1 # settle: the prompt drawn before the picture
# To look at: "[F] Revive".
shot revive-prompts-up
reject 'kept off the screen'
cmd revive down
expect 'revive: our V is down' 10
cmd revive prompt
expect 'revive prompt: offered true, our V down true' 5
happened 1 'prompt offered to a downed V'
expect "revive: the game.s prompts not drawn while our V is down" 5
# The widget holds an active prompt and hides it (said only then).
expect "revive: a prompt of the game.s kept off the screen, our V is down" 5
pause 2 # settle: V on the ground before the picture
# To look at: no "[F] Revive".
shot revive-prompts-down
cmd revive fresh
# (That took the test's prompt off: offered again as V stands up.)
expect 'revive prompt: \(test\) a prompt taken off' 5
cmd revive prompt on
expect "revive: the game.s prompts drawn again" 15
pause 3 # settle: V has stood up
cmd revive prompt
expect 'revive prompt: offered true, our V down false' 5
# To look at: "[F] Revive" again.
shot revive-prompts-after
cmd revive prompt off
query health health
expect_value "$health" '>' 0
reject 'watchdog: game thread silent'
