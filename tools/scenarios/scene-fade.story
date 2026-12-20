# A scripted host for scene-fade.sh: a full cutscene (tier 5) beside the
# guest, its camera's view sent every frame, its quest fading to black and
# back. Format: peer/src/main.cpp (scene, cast, camera, fade).
3 tier 5
3 scene base/quest/main_quests/prologue/q001/scenes/q001_01_intro.scene 5
4 cast own
5 camera on 45
7 fade out 1.5
11 fade in 1
15 camera off
17 scene off
17 tier 1
