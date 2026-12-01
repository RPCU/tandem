# Two games: Woodman (q105) fought by the partner: the host's boss, attacking the partner, with the same phase, bar, broken weak spot and death on both screens
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# BOSS_RECORD: another Character record (or kind:boss|chimera|cerberus,
# name:PART, as `boss spawn` takes it); default Character.sq026_woodman,
# what name:woodman found on 2026-11-29 (a name search needs the record in
# our names table or CET's names: instance a had neither, b30).
# To look at: the boss bar on both, if the game counts him a boss.
boss_fight "${BOSS_RECORD:-Character.sq026_woodman}" boss-woodman
