# A V never loses a limb or limps: every way to cut or cripple the guest's puppet (request, event, explosion, crippled leg) is refused, and an area hit on our V cuts nothing
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-22 (sweep)
# Friendly fire on (the default): the guest's grenade reaches our V.
ensure host
# The stand-in body (Character.TandemStandInWa, Panam's NPC body): it has a
# DismembermentComponent, so the event and the explosion reach our wraps. A
# real V body has none (the man's said neither, b32): the puppet spawns from
# that record. A look with no body keys alone does not give it: once a woman's
# look was heard on this game, that one is worn on a V's body (the sweeps of
# 2026-12-27, 00:32 and 20:20). None is sent either, else the puppet is built
# again as their V (testing.md, "A mock's body").
nolooks=$cache/no-looks
rm -rf "$nolooks" && mkdir -p "$nolooks"
cmd record Character.TandemStandInWa # the test reset takes it off
expect 'puppets spawn from Character.TandemStandInWa' 5
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --look-keys "$nolooks" --area-hit 3
expect 'player [0-9]+: puppet in the tandem_player' 60
expect 'spawning tandem-peer \(player [0-9]+, Character\.TandemStandInWa\)' 5
expect 'puppet [0-9]+: controller handed to the engine' 30
cmd puppet limbs tandem-peer
expect 'puppet limbs: dismemberment request, event, explosion and a crippled leg sent to the puppet' 10
expect "outcomes: player [0-9]+'s puppet keeps its limbs \(request, part 0\)" 5
expect "outcomes: player [0-9]+'s puppet keeps its limbs \(event\)" 5
expect "outcomes: player [0-9]+'s puppet keeps its limbs \(explosion\)" 5
expect "outcomes: player [0-9]+'s puppet keeps its limbs \(status effect BaseStatusEffect.CrippledLegLeft\)" 5
# The guest's grenade on our V: our game applies it, nothing comes off.
expect "outcomes: player [0-9]+'s area effect on our V: 20(\.0+)? physical" 15
reject 'loses part|cuts part'
reject 'watchdog: game thread silent'
