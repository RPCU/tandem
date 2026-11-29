# A partner in Berserk: its puppet plays the operating system's own look while it lasts, never its gameplay, and loses it when it ends
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-29 (sweep)
# combat-coverage.md, "Berserk, ground slam, superhero landing": the
# ability's status effect seen on the puppet (StatusVisuals); its area
# attacks are the guest's own game's.
# To look at: Berserk's red haze on the puppet, not on our screen
# (presence-berserk).
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male \
  --status BaseStatusEffect.BerserkPlayerBuff@4-14
expect 'joined \(player [0-9]+' 20
expect 'controller handed to the engine' 20
expect_peer 'status visuals on our V: BaseStatusEffect.BerserkPlayerBuff' 20
expect 'status: player [0-9]+ shows BaseStatusEffect.BerserkPlayerBuff on its puppet' 5
cmd presence status report
expect 'status: player [0-9]+.s puppet shows [1-9][0-9]*:.*BaseStatusEffect.BerserkPlayerBuff' 5
shot presence-berserk
# Our own V: no Berserk of the partner's (its effects are the puppet's look).
cmd presence status report
reject 'status: our V shows [1-9][0-9]* effect\(s\) to the others:.*BaseStatusEffect.BerserkPlayerBuff'
expect_peer 'status visuals on our V: none' 20
expect 'status: player [0-9]+ no longer shows BaseStatusEffect.BerserkPlayerBuff on its puppet' 5
reject 'status: player [0-9]+ shows .*BerserkPlayerBuff.*a record this game does not have'
reject 'watchdog: game thread silent'
