# As a host: a world node's instance (a bag, a newspaper) breaks here, and the mock guest hears the break as any break, of that instance
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-06 (ingame-test, instances a and c)
# Where: the sectors' data (node_prop nodebreak: a destructible node by
# the test field, the first still whole: a break lasts).
# Verdict: broken here (test query prop) the engine's way, the break told
# (a Fracture whose component is the instance, props::NodePart), the mock
# guest hears it.
# To look at: its fracture effect; nothing pushed.
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
expect 'joined \(player [0-9]+' 30
pause 3 # settle: the joined guest takes in our world (no line shows it)
node_prop nodebreak
mark
# As a hit past its threshold: the engine's own break of that instance.
cmd props break "$prop/$prop_part"
expect "props: broke node $prop/$prop_part here: told" 5
tag=$(printf '0x4e4f4445000000%02x' "$prop_part")
expect_peer "broke part $tag of $prop at \\(" 10
query body prop "$prop/$prop_part"
expect_value "$body" = broken
shot props-node-break
reject 'watchdog: game thread silent'
