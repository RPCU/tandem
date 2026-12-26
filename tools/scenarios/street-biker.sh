# As a guest: the riders of the host's street bikes ride round our V: how each sits, in numbers and in stills from the side
# shellcheck shell=bash disable=SC2317
# A street car's rider is drawn only once its hips say that it sits
# (npcs::ReadHips); a bike's is not judged, its hips never measured, so one
# that stands on its saddle would be seen (2026-12-26). This measures: the
# numbers the rule needs, and the stills to say what they mean. BIKE: the
# bikes' record; BIKER: who rides.
# To look at (street-biker-1 to -6): seated, hands to the bars, on the saddle;
# not upright through the bike, nor beside it.
ensure join
host_world - --mode idle --body female --traffic 4 \
  --traffic-vehicle "${BIKE:-Vehicle.v_sportbike1_yaiba_kusanagi}" \
  --npc "${BIKER:-Character.kab_tyger_claws_biker1_ranged1_saratoga_ma}"
expect 'in the session as player' 30
expect 'street: vehicle [0-9]+ .* spawning at' 30
expect 'npcs: proxy 50002 seated in seat_front_left' 30
expect 'npcs: proxy 50002 seen in its seat' 10
# Each goes round our V: in view of it now and then, and read then.
expect 'npcs: proxy 50002 drawn in seat_front_left of vehicle [0-9]+ ' 60
note "$(since | grep -oE 'proxy 50002 drawn in .*' | tail -1)"
for n in 1 2 3 4 5 6; do
  shot "street-biker-$n"
  pause 1 # the bikes ride on: another side of them each second
done
happened 6 'stills with the street bikes about us'
reject 'npcs: proxy 50002 not taken by the workspot'
reject 'watchdog: game thread silent'
