# As the host, our V grabs an NPC beside a disposal container and puts it in: the body goes for everyone, and the container has one use less
# shellcheck shell=bash disable=SC2317,SC2154
# needs the pilot
# The grab is the pilot's (the game's own grapple), the walk to the container
# its pad's; the container's choice is made by command, the way the
# interaction runs it (story interact use: with an NPC in V's arms it offers
# the takedown into the container).
# DISPOSAL_AT: a spot by a container (unset: found in game).
# To look at: the NPC put in by V, no body left beside it.
ensure host
at_device DISPOSAL_AT disposal 2 8
spot_here disposal 0 40 || fail "the container is not among the devices our game follows here"
container=$found_device
query before device "$container" state
far_here disposal || fail "the container is no longer in the game's list"
read -r cx cy _ <<<"$far_at"
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
expect 'joined \(player [0-9]+' 20
cmd god on
cmd npc spawn 1
expect 'npc spawn: 1 gangers' 10
pause 3 # settle: the ganger in the world and shared (no line says both)
mkdir -p "$out"
cat >"$out/grab-dispose.pilot" <<PILOT
limit 90
needs veh == 0
act target nearest
walk target within 1.6 pace walk timeout 30
act takedown grab
until takedown != 0 timeout 6
walk $cx $cy within 1.6 pace walk timeout 30
PILOT
pilot "$out/grab-dispose.pilot"
expect 'takedowns: our grab on [0-9]+ shown to the guests' 10
mark
cmd story interact use device disposal
expect 'interact use: (Nonlethal)?TakedownAndDispose[A-Za-z]* on DisposalDevice' 5
expect 'takedowns: our dispose on [0-9]+ shown to the guests' 15
expect 'takedowns: [0-9]+ disposed of: gone for everyone' 30
# The game's own count of the bodies it still takes (its value): one less.
query after device "$container" state
note "the container: $before, then $after"
expect_changed "${before##*value }" "${after##*value }" -1
shot takedowns-dispose
cmd god off
reject 'watchdog: game thread silent'
