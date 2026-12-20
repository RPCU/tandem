# A scripted host for scene-grip.sh: the scene's actor holds a prop, then
# the host says how it sits in the actor's hand, then moves it there.
# Format: peer/src/main.cpp (scene, cast, prop, grip). The inhaler in the
# left hand: its record's only placement slot is WeaponLeft (the right hand's
# slot refused it, 2026-12-20).
3 tier 4
3 scene base/quest/main_quests/prologue/q001/scenes/q001_01_intro.scene 4
4 cast own
5 prop 1 Items.FirstAidWhiffV0 own left
8 grip 1 0.03 0.06 0.01 1.2
12 grip 1 0.08 0.02 0.0 0.3
16 prop 1 off
17 scene off
17 tier 1
