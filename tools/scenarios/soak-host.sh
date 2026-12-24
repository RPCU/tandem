# Soak: the game hosts a simulated guest (PERSONA, default chaos: bad timing, leaving, vanishing, a lossy link; SEED; MINUTES, default 10): the game's world answers every request by its rules, nothing the referee rejects
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
ensure host
# The guest's V lines voiced on its puppet: mock ids, in no scene's
# screenplay, so their clips are not played on its face (fpp-poses.md,
# "V's face").
allow_fallback 'v lipsync'
# A conversation listened in waits on its owner's choice: its picks are
# read, not its options, an engine limit (the game's one choice widget:
# scene-replay.md §14).
allow_fallback 'listen hub'
# The chaos guest vanishes without a goodbye on purpose; while its region is
# held (a boss of its world fighting) its game runs our area, and a touch on
# a prop there in the seconds before its link times out is asked of a game
# that is gone: put back after 2 s, the designed path for a silent owner
# (2026-12-22: four, all asked after it vanished). The registry keeps no
# times, so this cannot be limited to its absence.
allow_fallback 'prop put back'
# Our V takes its hits but never goes down: unattended, it went down with
# the guest's and the lost session's death screen paused this world for
# the rest of the soak (2026-12-05; the death screen: revive-lost).
cmd god immortal
game_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
peer sim --role join "$game_ip:27450" --persona "${PERSONA:-chaos}" --seed "${SEED:-1}" --minutes "${MINUTES:-10}"
expect_peer 'sim: in the session as player [0-9]+' 30
expect 'joined \(player [0-9]+' 30
pause $((${MINUTES:-10} * 60 - 30))
# Where the guest's prop words went, for the log: the rests the plugin heard
# (late, or the record's already) against those our script put, and the
# host's refusals line (2026-12-22: 23 of 40 rests never put).
cmd props
reject 'watchdog: game thread silent'
reject 'consistency: puppet of player'
reject_peer 'sim-check: '
expect_peer 'sim summary: .* 0 violation\(s\)' 90
# (Off only now: off before the wait, with its fight still on, our V went
# down at 1 % and died 29 s later, two games' logs of 2026-12-22; the passes
# too ended "not playing".)
cmd god heal
cmd god off
