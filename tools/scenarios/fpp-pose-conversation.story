# A scripted host for fpp-pose-conversation.sh: its V in q101's apartment
# scene (q101_07c_johnny_triggers, a vanilla scene whose player actor's body
# sets are all for the first-person skeleton) at tier 4 (Tier4_FPPCinematic:
# a conversation), its camera's views sent, a line of its own V, then the
# scene over. Format: peer/src/main.cpp.
3 scene base\quest\main_quests\part1\q101\scenes\q101_07c_johnny_triggers.scene 4
3 moment on 4
3 camera on 70
8 voice 1000002 host 3
30 moment off
30 camera off
30 scene off
30 tier 1
