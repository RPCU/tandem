# As host: an NPC of ours sent walking straight through a joined player's body goes around it, as around our own V
# shellcheck shell=bash disable=SC2317
# scripted-moments.md, "An NPC's path through another V": V's template has
# an influence obstacle the NPCs' movement steers around, the puppet's had
# none; each body is given a clone of ours (Body.reds MakeObstacle). The
# mock stands in front of our V (--mode front); Judy is spawned 6 m ahead,
# beyond it, and sent to 3 m behind the puppet on the line through it.
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
expect 'body: our V.s influence obstacle .* taken for the bodies' 20
expect 'body: female body an obstacle to our NPCs. paths' 20
reject 'no influence obstacle for the female body'
pause 3
cmd npc spawn 1 Character.Judy
expect 'npc spawn: 1 gangers ahead' 10
pause 4
cmd npc walkpast
expect 'npc walkpast: our NPC sent [0-9.]+ m through player [0-9]+.s body' 10
# Around it: never closer than a body's radius (0.35 m) on the flat.
expect 'npc walkpast: closest (0\.(3[5-9]|[4-9])|[1-9])[0-9.]* m to player [0-9]+.s body' 20
cmd npc spawn clear
reject 'watchdog: game thread silent'
# By hand: Judy steps around the mock's body, never through it.
