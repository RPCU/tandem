# As a guest who leaves and hosts at once, with a player joining: what the new session brings is not taken for what the old one left, and saving unlocks
# shellcheck shell=bash disable=SC2317,SC2154
# docs/architecture/progression.md, "Saves". A tester left and hosted 0.3 s
# later: the new session's people counted as left behind, and 20 s on the
# game said to load the last save (2026-12-27). No save is written.
ensure join
peer host --mode front --body male
expect 'in the session as player' 30
expect 'save: leave solo -> session' 20
mark
cmd coop leave
cmd coop host
expect 'in the session as player 1' 20
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
expect 'joined \(player [0-9]+' 20
expect 'save: back from co-op: our own world is back, saving unlocked' 30
# Past the 20 s after which what stays locks saving until a load.
pause 22
cmd progress
expect 'saves: leave = stay, step solo, our lock false, .* left of a session: nothing' 10
reject 'save: stays locked'
reject 'watchdog: game thread silent'
$game stop >/dev/null # the menu's choice lasts for the game's run: a fresh one next
