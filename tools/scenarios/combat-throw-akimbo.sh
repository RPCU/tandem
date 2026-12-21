# As the host, a dual wielding guest throws grenades: each copy leaves their puppet's left hand, and the second pistol is back in it after each throw (the hands checked again), never gone until the next change of weapon
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female \
  --hold Items.Preset_Lexington_Default --hold-left Items.Preset_Unity_Default --throw 6
expect 'puppet [0-9]+: controller handed to the engine' 40
expect 'player [0-9]+: dual wields \(' 20
expect_peer 'we throw grenade [0-9]+' 20
expect "throws: player [0-9]+'s grenade [0-9]+ \(Items.GrenadeFragRegular\) launched from their puppet" 10
# The mock's Held never changed: the puppet's own check puts the pistol back.
expect 'player [0-9]+: hands hold .* after the ask: asked again' 5
expect 'player [0-9]+: holds Items.Preset_Lexington_Default / Items.Preset_Unity_Default \(true\)' 5
pause 2 # settle: the pistol spawning back in the left hand
query held held puppet
expect_value "$held" = 'Items.Preset_Lexington_Default Items.Preset_Unity_Default dual'
reject "not shown: no thrower or item"
reject 'its copy gone before its end'
reject 'watchdog: game thread silent'
