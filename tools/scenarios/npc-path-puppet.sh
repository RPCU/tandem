# As host: an NPC of ours sent walking straight through a joined player's body goes around it, as around our own V
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instance c)
# scripted-moments.md, "An NPC's path through another V": V's template has
# an influence obstacle the NPCs' movement steers around, the puppet's had
# none; each body is given a clone of ours (Body.reds MakeObstacle). The
# mock stands 3 m in front of our V, still and upright (--mode front
# --ahead 3); Judy is spawned 6 m ahead, beyond it, and sent to 3 m behind
# the puppet on the line through it. Without --ahead the mock swayed 2 m
# to each side at up to 1.2 m/s, crouching 4 s in 8: a body walking into
# Judy as she passed came 0.17 m near (2026-12-22, instance c), by the
# sway's phase alone.
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --ahead 3 --body female
expect 'joined \(player [0-9]+' 20
# Our V's obstacle is taken, and a body built, once per game: an earlier
# scenario's said them then (2026-12-20), so this game's whole log is read.
game_said() {
  local _
  for _ in $(seq "$2"); do
    remote "cd '$dir'; grep -qE \"$1\" \"\$(ls -t red4ext/logs/tandem-*.log | head -1)\"" && return 0
    pause 1
  done
  fail "no '$1' in this game's log"
}
game_said "body: our V.s influence obstacle .* taken for the bodies" 20
# The mock's body: female asked, male when no female V's look was heard
# here (tools/game.sh body_with_keys).
game_said "body: (fe)?male body an obstacle to our NPCs. paths" 20
reject 'no influence obstacle for the (fe)?male body'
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
