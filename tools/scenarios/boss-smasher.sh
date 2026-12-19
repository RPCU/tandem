# Two games: Adam Smasher fought by the partner: the host's boss, attacking the partner, with the same phase, bar, broken weak spot and death on both screens
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-02 (passes.txt, instance a)
# needs two games
# BOSS_RECORD: another Character record (or kind:boss|chimera|cerberus,
# name:PART, as `boss spawn` takes it); default Character.main_boss_adam_smasher.
# To look at: the same plates on him on both screens (the weak spot broken on both), the boss bar with its phase dividers on both HUDs, his fire at the partner.
boss_fight "${BOSS_RECORD:-Character.main_boss_adam_smasher}" boss-smasher
