# As host with the mock player: five gangers killed and thrown, each loses another limb on its ragdoll: which of its bodies each cut takes, told and in the log (presence::CutBodies)
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-27 (instance a)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
cmd npc spawn 5
expect 'npc spawn: 5 gangers ahead' 10
pause 4 # the five are in the world
cmd test query corpses kill
expect 'corpse test: 5 ganger' 10
pause 1 # settle: thrown, their ragdolls made
cmd test query corpses cut
expect 'corpse test: 5 dead ganger\(s\) lose a limb each' 5
pause 1 # the five cuts are told
for part in 0 1 2 3 4; do
  cuts=$(since | grep -cE "outcomes: [0-9]+ loses part $part " || true)
  [ "$cuts" -gt 0 ] || fail "no ganger lost part $part"
done
pause 12 # settle: every body at rest, told
rest=$(since | grep -cE 'corpse: npc [0-9]+ at rest after ' || true)
happened "$rest" "body at rest after a cut"
[ "$rest" -ge 4 ] || fail "only $rest of the 5 bodies came to rest"
note "bodies cut: $(since | sed -En 's/.*corpse: npc ([0-9]+) at rest.*\((.*) bodies cut\).*/\1 \2/p' | tr '\n' ',')"
reject 'watchdog: game thread silent'
