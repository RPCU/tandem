# As a guest: the mock host's world node instance breaks, and ours breaks the engine's way
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-06 (ingame-test, instance a)
# Where: the sectors' data (node_prop nodebreak, as props-node-break).
# Verdict: the host's break (a Fracture of the instance) reaches our game,
# which breaks its own instance (test query prop: broken).
# To look at: its fracture effect here; nothing pushed.
ensure join
node_prop nodebreak
read -r px py pz <<<"$prop_at"
tag=$(printf '0x4e4f4445000000%02x' "$prop_part")
peer host --mode front --body male --fracture "$prop:$tag:$px,$py,$pz@15"
expect 'in the session as player' 30
expect "glass: player [0-9]+ broke node $prop/$prop_part: broken here" 40
query body prop "$prop/$prop_part"
expect_value "$body" = broken
shot props-node-break-guest
reject 'watchdog: game thread silent'
