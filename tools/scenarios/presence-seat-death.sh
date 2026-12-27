# As a guest: a host's NPC killed in its seat plays the seat's death on its proxy (as VehicleDeathTask on the host), not a ragdoll in the seat
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure join
host_world - --mode idle --body female --traffic 4 --npc Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
expect 'in the session as player' 30
expect 'npcs: proxy [0-9]+ seated in seat_front_left' 30
# Out of sight until it sits, a third of a second on: a hit before is dropped,
# as nobody could aim at it (0.27 s after its seat, 2026-12-25).
expect 'npcs: proxy 50002 seen in its seat' 10
# Our lethal hit on the street driver (the mock's NPC 50002): the host says
# it dead and no reaction (its NPC would play the seat's death, which sends
# none), so our proxy plays the seat's own death, slumped (not in combat).
# (The mock's cars go through the cardboard pile of props-guest: its piece
# before and after, for a run that finds it gone, 2026-12-27.)
query pile prop ea9ee5726dec7865/1
cmd npc punch 0 npc 50002
expect 'npc punch: ' 5
expect_peer 'npc 50002 died' 10
expect 'reaction: proxy 50002 died in its seat seat_front_left with no death reaction from the host: the seat.s death \(type 1\)' 10
# How it sits after, in numbers (one that sits: hips 0.04 to 0.16 m, head
# 0.64 over its root) and, where its car is in view, in the still.
expect 'reaction: proxy 50002 dead in its seat: hips -?0\.[0-2][0-9]* m over its root, head -?[0-9.]+ m, ragdoll false' 5
shot presence-seat-death
query pile_after prop ea9ee5726dec7865/1
note "the cardboard pile's piece: ${pile:-}, then ${pile_after:-}"
reject 'reaction: proxy 50002 died with no death reaction from the host: ragdoll'
reject 'watchdog: game thread silent'
