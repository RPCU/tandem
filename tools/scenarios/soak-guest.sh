# Soak: the game as a guest of the simulated host (PERSONA, default companion; SEED; MINUTES, default 10): its NPCs fight, its story plays, nothing the referee rejects either way
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
ensure join
# The host's V lines voiced on its puppet: mock ids, in no scene's
# screenplay, so their clips are not played on its face (fpp-poses.md,
# "V's face").
allow_fallback 'v lipsync'
# A conversation listened in waits on its owner's choice: its picks are
# read, not its options, an engine limit (the game's one choice widget:
# scene-replay.md §14).
allow_fallback 'listen hub'
# (The simulated player goes down at times and sends no body pose.)
allow_fallback 'downed pose'
# A hit on a puppet whose pipeline picks an AI reaction (a stagger) a
# puppet does not run: its body twitches here, the V's own game plays the
# real reaction and its pose follows (degradations.md, as pair-arms,
# pair-aggro, pair-combat-target allow it).
allow_fallback 'hit shown by twitch'
peer sim --role host --persona "${PERSONA:-companion}" --seed "${SEED:-1}" --minutes "${MINUTES:-10}"
expect 'in the session as player' 30
expect_peer 'sim: player [0-9]+ \(.*\) joined' 30
expect 'npcs: guest, own crowd off' 30
pause $((${MINUTES:-10} * 60 - 60))
cmd npc count
expect "npcs shared: [0-9]+, own hidden: [0-9]+, in the session's record: [0-9]+" 10
reject 'watchdog: game thread silent'
reject 'consistency: proxy [0-9]+ (has no NPC on the host|was missing)'
# The sim's own checks: its world and the session's record never drifted apart.
reject_peer 'sim-check: '
expect_peer 'sim summary: .* 0 violation\(s\)' 90
