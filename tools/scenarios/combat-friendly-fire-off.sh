# As the host with friendly_fire = off, a guest's grenade never reaches our V: the guest's game does not even send it
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-22 (sweep)
ensure host friendly_fire=off
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --area-hit 3
# (The host logs its rules once per session, which the harness keeps across
# scenarios: the joiner hearing them is the check.)
expect_peer "the session's rules: friendly fire off" 30
query before health
# (Thrown, every 3 s, or nothing here is proven: the mock used to say nothing.)
expect_peer 'our grenade at player [0-9]+ not sent: the session.s rules keep it' 10
pause 10 # settle: nothing may take health off our V in this window
# Nothing took health off our V (it may only have grown back).
query after health
expect_value "$after" '>=' "$before"
reject "outcomes: player [0-9]+'s area effect on our V"
reject_peer 'our grenade hit player [0-9]+ for '
reject 'watchdog: game thread silent'
