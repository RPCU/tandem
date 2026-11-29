# A partner uses an inhaler (MaxDoc): the item is in its puppet's left hand while it uses it, its heal's own look plays on the puppet, and both go when it is done
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-29 (sweep)
# combat-coverage.md, "Healing and consumables": the item in the V's left
# hand for the animation (ConsumableUseEvents) is in its Held, so the puppet
# holds it; its status effect is shown, never applied (StatusVisuals).
# To look at: the inhaler in the puppet's left hand, its glow
# (presence-consumable).
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode ghost --body female \
  --hold Items.Preset_Lexington_Default --hold-left Items.FirstAidWhiffV0 --status BaseStatusEffect.FirstAidWhiffV0@6-12 --holster-at 20
expect 'joined \(player [0-9]+' 20
expect 'controller handed to the engine' 20
expect 'player [0-9]+: holds [A-Za-z_.]+ / Items.FirstAidWhiffV0' 20
# The game's own slots: the pistol in the right hand, the inhaler in the
# left, no pair of weapons. (Once its look has come, the puppet is made
# again and its items put in its hands anew: asked 0.2 s after that, its
# hands were still empty, 2026-11-29.)
pause 3
query held held puppet
expect_value "$held" = 'Items.Preset_Lexington_Default Items.FirstAidWhiffV0 single'
expect_peer 'status visuals on our V: BaseStatusEffect.FirstAidWhiffV0' 15
expect 'status: player [0-9]+ shows BaseStatusEffect.FirstAidWhiffV0 on its puppet' 5
shot presence-consumable
# What the puppet shows now, by the status system's own report.
cmd presence status report
expect 'status: player [0-9]+.s puppet shows [1-9][0-9]*:.*BaseStatusEffect.FirstAidWhiffV0' 5
expect 'status: player [0-9]+ no longer shows BaseStatusEffect.FirstAidWhiffV0 on its puppet' 15
# --holster-at: both hands empty again.
expect_peer 'weapon holstered' 30
pause 4
query away held puppet
expect_value "$away" = 'none none single'
reject 'watchdog: game thread silent'
