# Two games: the partner summons its own car and drives it remotely: our copy of its car follows its state with nobody in it, the partner's puppet stays on foot, and the copy stays parked where it stopped
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# needs two games
# Where: the test field (a summoned car can reach it).
# To look at (the pair of screenshots): the partner's car rolling on both
# screens with nobody at the wheel, the partner's V standing where it was.
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
pcmd garage summon
# Its answer is noted, not kept to: the engine answers false although the
# car comes (as garage-summon-host); the car's own line below is the proof.
expect_partner 'garage: summon asked \((true|false)\)' 10
expect_partner "garage: our $VEHICLE is here" 60
pmark
mark
pcmd remote own
expect_partner 'remote: our V takes control of our own car [0-9a-f]+ ' 10
expect_partner 'remote: our V drives remotely [0-9a-f]+, [0-9.]+ m from its body([^,]|$)' 10
expect_partner "our seat: $VEHICLE tandemRemote \(car of player 0\)" 10
# Ours: its car followed (the copy it left, or a new one), its puppet on foot.
expect "player [0-9]+: drives $VEHICLE remotely" 10
reject "player [0-9]+: seated in "
query seated mounted puppet
expect_value "$seated" = none
pquery pbefore remote
expect_value "$pbefore" '~' '^vehicle .* 0$'
query before car player "$pid"
pcmd remote push 10
pause 4 # settle: the pushed car rolls to a stop (one impulse), its places compared after on both games (no line says it stopped)
# At rest first, the same place twice 1 s apart (20 s at most), as
# pair-remote-car: the two games are asked one after the other, and a car
# still rolling was read 3.2 m further on by the second (failed 2026-12-27).
rolled=''
for _ in $(seq 1 10); do
  query after car player "$pid"
  awk -v a="${rolled:-0 0 0}" -v b="$after" 'BEGIN { split(a, p, " "); split(b, q, " "); exit !(sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) < 0.2) }' && break
  rolled=$after
  sleep 1
done
pquery pafter remote
note "the car here: $before -> $after; on the partner's game: $pafter"
awk -v a="$before" -v b="$after" 'BEGIN { split(a, p, " "); split(b, q, " "); d = sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2); exit !(d > 3) }' ||
  fail "our copy of the partner's car did not move with its remote drive ($before -> $after)"
awk -v a="$after" -v b="$pafter" 'BEGIN { split(a, p, " "); split(b, q, " "); d = sqrt((q[2] - p[1]) ^ 2 + (q[3] - p[2]) ^ 2); exit !(d < 3) }' ||
  fail "the partner's car stands apart on the two games ($after / $pafter)"
shot pair-remote-own-car
pshot pair-remote-own-car-partner
# Out of it: the copy left parked where it stopped.
mark
pmark
pcmd remote off
expect_partner 'remote: our V is back in its body' 10
expect 'player [0-9]+: car left parked' 10
reject 'watchdog: game thread silent'
