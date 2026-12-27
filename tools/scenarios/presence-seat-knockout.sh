# As a guest: a host's NPC knocked out in its seat slumps there on its proxy, as one killed does, not a ragdoll half through its car
# shellcheck shell=bash disable=SC2317,SC2154
ensure join
host_world - --mode idle --body female --traffic 4 --npc Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
expect 'in the session as player' 30
expect 'npcs: proxy [0-9]+ seated in seat_front_left' 30
expect 'npcs: proxy 50002 seen in its seat' 10
# Our non-lethal blows on the street driver (the mock's NPC 50002), some 16 of
# its 100 each (2026-12-27), until the host says it knocked out: one more
# would kill it.
for _ in $(seq 1 12); do
  cmd npc punch soft 1000 npc 50002
  pause 0.7 # the host's word on it
  ! grep -aq 'npc 50002 knocked out by player' "$peer_log" || break
done
expect 'npc punch: ' 5
expect_peer 'npc 50002 knocked out by player' 10
expect 'npcs: proxy 50002 knocked out' 10
expect 'reaction: proxy 50002 knocked out in its seat seat_front_left: the seat.s death \(type 1\), no ragdoll' 5
# As one dead in its seat sits (hips 0.10 m, head 0.60 over its root).
expect 'reaction: proxy 50002 knocked out in its seat: hips -?0\.[0-2][0-9]* m over its root, head -?[0-9.]+ m, ragdoll false' 5
reject 'reaction: proxy 50002 does not slump'
shot presence-seat-knockout
reject 'watchdog: game thread silent'
