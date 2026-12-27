# As a guest, a look at why nobody is seen on the host's street bike: lap by lap one switch more, two stills as it goes by, where its rider is
# shellcheck shell=bash disable=SC2317
# A measurement, not a check (2026-12-27: three runs said "drawn", nobody on the
# bike). VEHICLE_RIDDEN: a car, to see whether the mock's driver shows there.
# To look at (probe-SWITCH-1, -2): from which switch on somebody sits there.
ensure join
host_world - --mode idle --body female --traffic 1 \
  --traffic-vehicle "${VEHICLE_RIDDEN:-Vehicle.v_sportbike1_yaiba_kusanagi}" \
  --npc Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
expect 'in the session as player' 30
expect 'street: vehicle [0-9]+ .* spawning at \(-901\.0+, 1879\.50*,' 30
# Beside its way (a circle of 14 m, 12.6 s round), facing it.
# no ground: the test field, flat, 6 m from where V stands
cmd teleport "-909.0 1879.5 36.3 -90"
expect 'npcs: proxy 50002 drawn in seat_front_left of vehicle [0-9]+ ' 60
cmd npc rider 50002 list
for switch in none show again toggle awake look out in; do
  cmd npc rider 50002 "$switch"
  # Behind us or far, then in front.
  await_value metres '>' 14 15 rider 50002 metres
  await_value metres '<' 11 15 rider 50002 metres
  cmd npc rider 50002 where
  shot "probe-$switch-1"
  shot "probe-$switch-2"
done
cmd npc rider 50002 list
expect 'npc rider: 50002 parts' 10
note "$(since | grep -oE 'npc rider: 50002 (where|parts).*' | cut -c1-400)"
happened 8 'laps with one switch more each'
