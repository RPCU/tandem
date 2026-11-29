# As host, a guest's arm cyberware on our NPCs: mantis blades, gorilla arms and monowire in its puppet's hand, each charged strike landing with that weapon, the mantis kill cutting the arm it landed on, the one-punch mark on the gorilla's kill with its slow motion kept off our V
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-29 (sweep)
# combat-coverage.md, "Arm cyberware". The mock guest strikes as the game
# would (--strike mantis|gorilla|monowire: the arm held, a strong melee
# attack, the attack record the Relic's charged attacks queue; the monowire
# names none: a stand-in): what is checked is the host's side, its NPC
# struck by the puppet's own copy of the arm.
allow_fallback "record substituted"
ensure host
address=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
arm_run() {
  local kind=$1 record=$2 type=$3
  mark
  # Earlier ones may have killed everyone around V: three gangers to strike.
  cmd npc spawn 3
  peer join "$address":27450 --mode idle --body female --hit-npcs 1 --strike "$kind"
  expect_peer "holding $record" 10
  expect_peer "hit npc [0-9]+ \($kind\): 35 health, 0 poise, flags 0x4" 30
  # The strike's hit is our NPC's, from the puppet with its copy of the arm.
  expect "outcomes: npc [0-9]+ took player [0-9]+'s strike \([^)]*\): [0-9.]+ health, with $record \($type\)" 15
  expect 'npcs: [0-9]+ died \(killer: player ([2-9]|[1-9][0-9]+)\)' 60
}
# Mantis blades: a blade's kill cuts the arm the strike landed on, clean
# (wound 0), every proxy told.
arm_run mantis Items.MantisBlades Cyb_MantisBlades
expect "outcomes: [0-9]+ struck by player [0-9]+: [0-9.]+ of [0-9.]+ health, 0(\.0+)? poise, flags 4, zone 2" 5
expect "outcomes: [0-9]+'s killing strike cuts part 0 \(wound 0, weapon Items.MantisBlades\)" 10
expect_peer 'npc [0-9]+ loses part 0' 10
pkill -x tandem-peer
expect 'player [0-9]+ left' 30
# Gorilla arms: the guest's one-punch mark lands on the body it killed (its
# ragdoll here); vanilla then slows "the player", our V: kept off it.
arm_run gorilla Items.StrongArms Cyb_StrongArms
expect_peer 'npc [0-9]+: the one-punch mark on its body \(--strike gorilla\)' 10
expect 'npcs: [0-9]+ gets BaseStatusEffect.GorillaArmsOnePunchNPCMark from player [0-9]+' 10
expect "outcomes: a guest's one-punch slow motion kept off our V" 10
query dilation dilation
expect_value "$dilation" = no
pkill -x tandem-peer
expect 'player [0-9]+ left' 30
# Monowire: a whip, its record unknown to the mock (a stand-in names it).
arm_run monowire Items.NanoWires Cyb_NanoWires
pkill -x tandem-peer
expect 'player [0-9]+ left' 30
reject 'watchdog: game thread silent'
