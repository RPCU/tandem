# As host: a guest's world vehicle shows its owner's brake and reverse lamps, indicators, horn and an open door here: each change reaches its proxy, the engine's own lamps calls taking it (the feature "vehicle lamps" on)
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance c)
ensure host
address=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
peer join "$address":27450 --name far --mode region --region-far 400 --region-walk-at 5 \
  --region-speed 25 --region-npcs 1 --region-cars 2 --region-lamps
expect 'in the session as player|joined \(player' 30
expect_peer 'street: running 2 vehicle\(s\) of our own' 20
expect 'regions: linked with player [2-9]' 40
expect 'street: vehicle [0-9]+ .* of player [2-9] \(flags [0-9]+\) spawning at' 30
# Each turn of the first car's (2 s each): brake, reverse, left, right, horn, a door.
expect 'street: vehicle [0-9]+ signals [0-9]+ -> 1 \(lamps true\)' 30
expect 'street: vehicle [0-9]+ signals 1 -> 2 \(lamps true\)' 10
expect 'street: vehicle [0-9]+ signals 2 -> 4 \(lamps true\)' 10
shot street-lamps-left
expect 'street: vehicle [0-9]+ signals 4 -> 8 \(lamps true\)' 10
expect 'street: vehicle [0-9]+ signals 8 -> 16 \(lamps true\)' 10
expect 'street: vehicle [0-9]+ signals 16 -> 256 \(lamps true\)' 10
shot street-lamps-door
expect 'street: vehicle [0-9]+ signals 256 -> 0 \(lamps true\)' 10
reject 'vehicle lamps is off|lamps false'
reject 'watchdog: game thread silent'
