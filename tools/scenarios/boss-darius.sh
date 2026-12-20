# Two games: Darius (mq062) fought by the partner: the host's boss, attacking the partner, with the same phase, bar, broken weak spot and death on both screens
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-02 (passes.txt, instance a)
# needs two games
# BOSS_RECORD: another Character record (or kind:boss|chimera|cerberus,
# name:PART, as `boss spawn` takes it); default his exo, Character.mq062_Yard_Combat2_Exosqueleton (name:darius found
# Character.ma_std_arr_03_darius, no boss).
# To look at: the exo on both screens, the boss bar on both.
boss_fight "${BOSS_RECORD:-Character.mq062_Yard_Combat2_Exosqueleton}" boss-darius
