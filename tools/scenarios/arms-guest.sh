# As a guest, our V's arm cyberware on the host's NPCs: mantis blades, gorilla arms and monowire installed and drawn, swung and charged at a proxy by the pilot, each hit a melee strike naming its attack record, the charged ones strong melee, the status effects they put on the proxy sent to its owner
# shellcheck shell=bash disable=SC2317,SC2153,SC2154 # (SC2153, SC2154: $RECORD, $peer_log, $peer_mark are tools/scenario.sh's)
# combat-coverage.md, "Arm cyberware". The swings are the game's own (the
# pilot's pad: light taps, then the trigger held for the charged attack).
ensure join
host_world recordings/npcs.rec --mode idle --body female
expect 'puppet 6[0-9]{4}: clips walk' 60
# $3 strong: its charged attack must land (strong melee). Gorilla arms':
# not asserted. In b30, b32 and 2026-12-05 each charged blow ran (the host
# heard the swing, weapon event 200, 1.6 to 1.8 m from the proxy, facing
# it) and none reached the proxy's hit pipeline (no strike, the "our hit on
# proxy N sent nothing" probe silent) while light swings landed: it misses
# before any code of ours sees it (combat.md §13.201, cause open).
arm_run() {
  local record=$1 type=$2 strong=$3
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
  # A charged attack is strong melee (gamedataAttackType 12).
  if [ "$strong" = strong ]; then
    expect_peer 'npc [0-9]+ struck by player [0-9]+: .*, type 12, attack 0x[0-9a-f]{6,}' 5
  else
    note "$record: $(tail -n +$((peer_mark + 1)) "$peer_log" | grep -cE 'npc [0-9]+ struck by player [0-9]+: .*, type 12,') charged blow(s) landed (not asserted), $(since | grep -cE 'outcomes: our hit on proxy [0-9]+ sent nothing') hit(s) on the proxy that sent nothing"
  fi
  note "$record: $(since | grep -cE "combat: status effect $RECORD on proxy [0-9]+ sent to its owner") status effect(s) of our hits sent to the host"
}
arm_run Items.MantisBlades Cyb_MantisBlades strong
arm_run Items.StrongArms Cyb_StrongArms light
arm_run Items.NanoWires Cyb_NanoWires strong
cmd test arms holster
reject 'watchdog: game thread silent'
