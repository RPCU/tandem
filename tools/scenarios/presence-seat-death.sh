# As a guest: a host's NPC killed in its seat plays the seat's death on its proxy (as VehicleDeathTask on the host), not a ragdoll in the seat
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure join
host_world - --mode idle --body female --traffic 4 --npc Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
expect 'in the session as player' 30
expect 'npcs: proxy [0-9]+ seated in seat_front_left' 30
# Our lethal hit on the street driver (the mock's NPC 50002): the host says
# it dead and no reaction (its NPC would play the seat's death, which sends
# none), so our proxy plays the seat's own death, slumped (not in combat).
cmd npc punch 0 npc 50002
expect 'npc punch: ' 5
expect_peer 'npc 50002 died' 10
expect 'reaction: proxy 50002 died in its seat seat_front_left with no death reaction from the host: the seat.s death \(type 1\)' 10
shot presence-seat-death
reject 'reaction: proxy 50002 died with no death reaction from the host: ragdoll'
reject 'watchdog: game thread silent'
