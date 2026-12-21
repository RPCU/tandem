# Two games: a boss's grab of the partner decided on the host's game: its sweep finds the partner's puppet by the copy of V's hit capsule, the host's boss plays its half of the finisher pair with the puppet, and the partner's V plays its own half on its game (one grab, the boss's owner's)
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# BOSS_RECORD: another Character record (or kind:boss|chimera|cerberus,
# name:PART, as `boss spawn` takes it); default kind:cerberus, whose only
# blow is the grab (research §13.209: a finisher pair, melee.es
# cerberus_grab_01). Research §13.413: the grab's sweep finds the Player
# layer alone, the puppet's capsule (Body.reds), armed for the attack
# (Grabs.reds); the engine's finisher plays an NPC target as one.
# To look at: the robot holding the partner's puppet on the host's screen, the partner's V in its half on the partner's.
BOSS_GRAB=1
BOSS_GRAB_OWNER=1
BOSS_INVULNERABLE=1
boss_fight "${BOSS_RECORD:-kind:cerberus}" boss-grab-owner
