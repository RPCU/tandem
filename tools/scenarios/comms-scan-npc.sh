# As a host: our V's scanner looks at an NPC whose network it did not know; the linked partner (the mock guest) is told to pulse that network, from the NPC's access point
# shellcheck shell=bash disable=SC2317
# save: netrunner fresh
# Where: COMMS_AT (a fixture or "X Y Z": NPCs on a network within 40 m, that
# network not yet known to the save), else the places below in turn. A network
# once pulsed is known until the save is loaded again.
# The other way (a partner's pulse drawn from our copy of the device):
# comms-network, passed.
# To look at: the beams from the NPC to its network's devices.
ensure host
cmd god on
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
expect 'comms: link with tandem-peer: [0-9] -> 3' 40
# Places tried in turn until one has such an NPC (a guard on its area's
# network): spawned test gangers are on none (2026-12-26).
found=''
places=("turret-yard" "arasaka-park" "-791.51 1939.86 38.46" "race-finish" "melee-out" "jpn-junk" "clouds-locker" "kabuki-netrunner" "drake-ave" "dogtown" "h11-basement")
[ -z "${COMMS_AT:-}" ] || places=("$COMMS_AT")
for place in "${places[@]}"; do
  at "$place" try || continue
  pause 6 # settle: its people stream in; no line says when
  mark
  cmd comms scan
  expect 'comms: scan: ' 5
  said=$(since | grep -aoE 'comms: scan: .*' | tail -1)
  note "$place: $said"
  if grep -qE 'network [0-9a-f]+: not known yet, looked at' <<<"$said"; then
    found=$place
    break
  fi
done
[ -n "$found" ] || fail "not staged: no NPC on a network our V does not know at any of the ${#places[@]} places"
scan=$(since | grep -oE 'comms: scan: an NPC .*' | tail -1)
note "$scan"
grep -q 'not known yet, looked at' <<<"$scan" || fail "the network was known before the scan, so nothing is told (load the save again): $scan"
network=$(sed -nE 's/.*network ([0-9a-f]+):.*/\1/p' <<<"$scan")
[ -n "$network" ] || fail "the NPC's network has no access point: $scan"
expect "comms: our scan of an NPC pulsed the network from device $network for the linked \([0-9]+ s\)" 5
expect_peer "player 1 pulsed the network from device $network \([0-9]+ s\)" 5
shot comms-scan-npc
told=$(since | grep -c 'comms: our scan of an NPC pulsed the network')
note "said $told time(s), one partner linked"
[ "$told" = 1 ] || fail "one look said $told times"
cmd god off
reject 'watchdog: game thread silent'
