# As a guest, our V's arm cyberware on the host's NPCs: mantis blades, gorilla arms and monowire installed and drawn, swung and charged at a proxy by the pilot, each hit a melee strike naming its attack record, the charged ones strong melee, the status effects they put on the proxy sent to its owner, none of the proxy's own swings stunning our V
# shellcheck shell=bash disable=SC2317,SC2153 # (SC2153: $RECORD is tools/scenario.sh's)
# regression: passed in game 2026-12-06 (passes.txt, instance c)
# combat-coverage.md, "Arm cyberware". The swings are the game's own (the
# pilot's pad: light taps, then the trigger held for the charged attack).
ensure join
host_world recordings/npcs.rec --mode idle --body female
expect 'puppet 6[0-9]{4}: clips walk' 60
arm_run() {
  local record=$1 type=$2
  mark
  cmd test arms "$record"
  expect "test arms: $record \($type\) installed and drawn" 10
  await_report 14 "test arms: installed $record, held $record \($type\)" test arms report
  # The host hears what our V holds: the arm, in our puppet's right hand.
  expect_peer 'player [0-9]+ holds 0x[0-9a-f]{6,} / 0x0' 10
  pilot tools/pilot/routines/arms.pilot
  # Each hit on the proxy: measured here, a melee strike for the host,
  # its attack the arm's own record (not none): the mantis blades' are
  # MantisBladesAttacks.MantisBladesComboAttack1 and
  # MantisBladesAttacks.MantisBladesComboAttack2 (their ids, b29), the
  # others by name or id ($RECORD).
  expect 'combat: hit on proxy [0-9]+ for [0-9.]+, for the host' 10
  expect "outcomes: strike on proxy [0-9]+: [0-9.]+ health, [0-9.]+ poise, flags [0-9]+, zone [0-9]+, part -?[0-9]+, attack $RECORD" 5
  expect_peer 'npc [0-9]+ struck by player [0-9]+: [1-9][0-9]* health, [0-9]+ poise, flags 0x[0-9a-f]*[4-7c-f], zone [0-9]+, part -?[0-9]+, type (7|12), attack 0x[0-9a-f]{6,}' 10
  # A charged attack is strong melee (gamedataAttackType 12), the gorilla
  # arms' too: the pilot charges from 1.2 m, within their reach. Still none
  # reached the proxy's pipeline from 0.7 m (2026-12-05 16:44): the
  # "weapons: our V's melee attack" probe says what spawned (§13.201).
  expect_peer 'npc [0-9]+ struck by player [0-9]+: .*, type 12, attack 0x[0-9a-f]{6,}' 5
  note "$record: $(since | grep -cE "combat: status effect $RECORD on proxy [0-9]+ sent to its owner") status effect(s) of our hits sent to the host"
  # The proxy's own swings at our V act on nothing by themselves (the idle
  # host sends no hit): no stun cuts our blows short (combat.md §13.201).
  note "$record: $(since | grep -cE "combat: a proxy's own hit's status effects dropped: on our V") proxy swing(s) at our V without their status effects"
  reject 'status: our V shows [1-9].*BaseStatusEffect\.QuickMeleeStun'
}
# A fresh host before each arm after the first: an arm's round puts the
# recording's three NPCs down (the gorilla arms' blows land since their
# proxies keep their place, research §13.211), and the monowire found only
# a knocked-out copy (2026-12-05 20:42). The session ends, the guest joins
# again, the proxies come back standing.
fresh_host() {
  mark
  pkill -x tandem-peer
  expect 'session ended' 60
  mark
  host_world recordings/npcs.rec --mode idle --body female
  expect 'joining again' 15
  expect 'in the session as player' 30
  expect 'puppet 6[0-9]{4}: clips walk' 60
}
arm_run Items.MantisBlades Cyb_MantisBlades
fresh_host
arm_run Items.StrongArms Cyb_StrongArms
fresh_host
arm_run Items.NanoWires Cyb_NanoWires
cmd test arms holster
reject 'watchdog: game thread silent'
