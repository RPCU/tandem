# Two games: Kurt Hansen (q307) fought by the partner: the host's boss, attacking the partner, with the same phase, bar, broken weak spot and death on both screens; his knife look on the partner's proxy too
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# needs two games
# BOSS_RECORD: another Character record (or kind:boss|chimera|cerberus,
# name:PART, as `boss spawn` takes it); default Character.q304_kurt_miniboss (name:kurt's pick, by its id).
# To look at: his knife and pistol looks on both screens, the boss bar on both.
BOSS_AI_EVENT=KnifeOn
boss_fight "${BOSS_RECORD:-Character.q304_kurt_miniboss}" boss-kurt
# His thrown knives (ThrowableKnifeNPC): a copy from his proxy on the partner, if he threw one.
reject_partner 'is not an NPC.s throwing knife here'
if psince | has -E "throws: npc [0-9]+'s knife [0-9]+ .* launched from its proxy"; then note "his knife flew from his proxy on the partner"; fi
