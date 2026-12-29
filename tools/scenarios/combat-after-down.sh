# As host with the mock player up: our V, hunted, goes down and is revived: it leaves its combat when its hunters are gone, and its next fight is one again
# shellcheck shell=bash disable=SC2317,SC2154
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --revive 3
expect 'joined \(player [0-9]+' 20
expect 'revive: another player is here: our V goes down instead of dying' 20
# An earlier scenario's revive must not make this fall an "out" (300 s cooldown).
cmd revive fresh
expect 'revive fresh: no recent revive' 5
query before combat
expect_value "$before" = calm
cmd npc hostile
expect 'stealth: combat state 1' 30
# The engine drops our V's count of its hunters at a death: kept here
# (research stealth.md 13.527; soak-guest left V in combat, 2026-12-27).
cmd revive down
expect 'revive: our V is down \(revivable\)' 10
expect 'hunter count: our V went down and still counts who hunts it' 5
expect 'revive: our V is up at 40 %' 30
cmd npc hostile clear
pause 5 # settle: the gangers are gone, their trackers with them
query after combat
expect_value "$after" = calm
# Its next fight, after a down: in and out as before it.
cmd npc hostile
expect 'stealth: combat state 1' 30
cmd npc hostile clear
expect 'stealth: combat state 2' 15
reject 'combat: our V in combat by the engine.s count, nobody known'
reject 'our V dies: death screen'
reject 'watchdog: game thread silent'
