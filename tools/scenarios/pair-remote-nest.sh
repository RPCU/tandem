# Two games: our V takes a sniper nest: the partner's copy of it turns with our hands and draws its fire, its party entry says "Remote control", and our time bubble centres on the nest
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instances a and c)
# needs two games
# Where: NEST_AT (a fixture or "X Y Z": a sniper nest within 60 m, Phantom
# Liberty's Dogtown), else found (find_spot).
# To look at (the pair of screenshots): ours through the nest's scope, the
# partner's copy pointing where ours looks, its shots' tracers from it.
ensure host
# NEST_AT, else the stand by the one nest the sectors place, q303's atop a
# tower (tools/scenarios/placed.txt, research §13.210: the game may show it
# only in its quest), else a nest found within 60 m of the Dogtown spot find-dogtown
# kept for this game ($cache/spots.txt) or of the activity pins nearest it
# (find_spot SPOT_FROM; kept in the spots file for the next run), else
# of the `dogtown` fixture. None of the other fixtures, nor the pins near
# the test field, had a nest (2026-12-01). Pins of every sort, those in
# Dogtown only (SPOT_DISTRICT): the 16 activity pins nearest its fixture
# were mostly Pacifica's (2026-12-05).
if [ -z "${NEST_AT:-}" ]; then
  # shellcheck disable=SC2034 # (find_spot's)
  SPOT_DISTRICT=dogtown
  # shellcheck disable=SC2034 # (find_spot's)
  SPOT_FROM=$(awk '$1 == "dogtown" { print $2, $3, $4 }' "$cache/spots.txt" 2>/dev/null | tail -1)
  # Else the `dogtown` fixture (a journal pin in Dogtown: fixtures.txt).
  [ -n "$SPOT_FROM" ] || SPOT_FROM=$(spot dogtown | awk '{ print $1, $2, $3 }')
  [ -n "$SPOT_FROM" ] || fail "no Dogtown spot (sniper nests stand only there): run find-dogtown first, or set NEST_AT"
fi
at_device NEST_AT nest 0 60
cmd god on
partner_join
pcmd god on
cmd device near nest
expect 'devices: nearest nest [0-9a-f]+ [A-Za-z]+ at ' 10
nest=$(since | grep -oE 'nearest nest [0-9a-f]+' | tail -1 | cut -d' ' -f3)
note "the nest: $nest"
pnear nest "$nest"
mark
pmark
cmd remote nest
expect "remote: our V takes control of nest $nest" 5
expect "remote: our V holds device $nest, [0-9.]+ m from its body" 5
expect "turrets: our V holds $nest: where it points said to the others" 5
expect_partner "turrets: $nest is in player [0-9]+.s hands: our copy follows it" 10
expect_partner 'hud: player [0-9]+ ".*" health [0-9]+ % status remote' 10
reject 'spectate: our V is in a scripted moment'
cmd time scan 0.2 3
expect 'time: bubble of player 1: [0-9]+ NPC\(s\), centred on its remote view at ' 5
expect_partner 'time: bubble of player 1: [0-9]+ NPC\(s\), centred on its remote view at ' 10
shot pair-remote-nest
pshot pair-remote-nest-partner
compare devices "$nest"
mark
pmark
cmd remote off
expect 'remote: our V is back in its body' 5
expect_partner "turrets: $nest is out of player [0-9]+.s hands" 10
reject 'watchdog: game thread silent'
