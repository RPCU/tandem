# As a guest: the riders of the host's street bikes ride round our V: how each sits, in numbers and in stills from the side
# shellcheck shell=bash disable=SC2317
# A street car's rider is drawn only once its hips say that it sits
# (npcs::ReadHips); a bike's is not judged, its hips never measured, so one
# that stands on its saddle would be seen (2026-12-26). This measures: the
# numbers the rule needs, and the stills to say what they mean. BIKE: the
# bikes' record; BIKER: who rides.
# To look at (street-biker-1 to -16): the bike goes by from right to left, 8 m
# off, in two or three of them: seated, hands to the bars, on the saddle; not
# upright through the bike, nor beside it. (Behind us stands one with nobody.)
ensure join
# One bike rides a circle of 14 m round (-915.0, 1879.5), where the host first
# hears our V, once in 12.6 s; four had one rider, and none of twelve stills
# from the middle showed that one (2026-12-27).
host_world - --mode idle --body female --traffic 1 \
  --traffic-vehicle "${BIKE:-Vehicle.v_sportbike1_yaiba_kusanagi}" \
  --npc "${BIKER:-Character.kab_tyger_claws_biker1_ranged1_saratoga_ma}"
expect 'in the session as player' 30
expect 'street: vehicle [0-9]+ .* spawning at \(-901\.0+, 1879\.50*,' 30
# Beside its way, facing it.
# no ground: the test field, flat, 6 m from where V stands
cmd teleport "-909.0 1879.5 36.3 -90"
expect 'npcs: proxy 50002 seated in seat_front_left' 30
expect 'npcs: proxy 50002 seen in its seat' 10
expect 'npcs: proxy 50002 drawn in seat_front_left of vehicle [0-9]+ ' 60
note "$(since | grep -oE 'proxy 50002 drawn in .*' | tail -1)"
# Twice round, one still after the other: in view for some 2 s each time.
for n in $(seq 1 16); do
  shot "street-biker-$n"
  pause 0.4 # the bike rides on
done
happened 16 'stills across the way of a street bike'
reject 'npcs: proxy 50002 not taken by the workspot'
reject 'on a bike: drawn as it is'
reject 'watchdog: game thread silent'
