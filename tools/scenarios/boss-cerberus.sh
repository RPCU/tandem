# Two games: Cerberus (q305) as vanilla runs it, hunting the partner: the host's boss detects and targets the partner, its grab (its only attack, a kill) lands on the partner's game and the partner's V goes out and gets up, its scan heard by the partner's proxy, the partner cloaked seen cloaked, the partner's hits leave it unhurt on both games, its scripted kill done to the partner's V on the partner's game, its removal on both
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# regression: passed in game 2026-12-06 (passes.txt, instance a)
# needs two games
# BOSS_RECORD: another Character record (or kind:boss|chimera|cerberus,
# name:PART, as `boss spawn` takes it); default kind:cerberus.
# Vanilla's Cerberus (research §13.209, §13.241): no ordinary blow or shot,
# its fight is the grab (a finisher pair ending in ForceKill) and the
# ranged kill; its record makes it immortal, IsInvulnerable and healthless;
# q305 ends with V's escape, never its death (`boss kill` is the scenario's
# cleanup, the shared death path).
# To look at: the robot's scan and eyes on both screens, its pick of the partner once it sees them, the grab's finisher on the partner's screen.
BOSS_AI_EVENT=CerberusScan
BOSS_CAMO=1
BOSS_SCRIPTED_KILL=1
BOSS_GRAB=1
BOSS_INVULNERABLE=1
boss_fight "${BOSS_RECORD:-kind:cerberus}" boss-cerberus
