# A partner's puppet lets its gun fall: the copy is emptied at once; our V's own gun of the same record, dropped beside it, stays
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-24 (instance a)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --ahead 2 --body female --hold Items.Preset_Unity_Default
expect 'joined \(player [0-9]+' 20
expect 'player [0-9]+: holds Items.Preset_Unity_Default / none \(true\)' 20
pause 4 # settle: the gun spawned in the puppet's hand and seen there
staged
mark
cmd loot puppet drop
expect "loot puppet drop: player [0-9]+'s puppet, Items.Preset_Unity_Default seed [0-9]+" 5
expect "loot: Items.Preset_Unity_Default that player [0-9]+'s puppet let fall is a copy: emptied" 5
# To look at: no gun with a loot card at the partner's feet.
pause 1 # settle: the emptied drop gone before the picture
shot loot-puppet-gun
# Ours, the same gun: the partner's is not told from it by its record.
mark
cmd loot drop Items.Preset_Unity_Default
expect 'loot drop: Items.Preset_Unity_Default x1, shared true' 10
expect 'loot: world item [0-9]+ \(ours\) found in our world' 10
pause 3 # settle: past the 2 s in which a drop is looked at
reject 'is a copy: emptied'
cmd loot take
expect 'loot take: world item [0-9]+, true \(bag 1 -> 0' 10
reject 'watchdog: game thread silent'
