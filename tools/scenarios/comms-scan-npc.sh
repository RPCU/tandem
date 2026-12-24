# As a host: our V's scanner looks at an NPC whose network it did not know; the linked partner (the mock guest) is told to pulse that network, from the NPC's access point
# shellcheck shell=bash disable=SC2317
# Where: COMMS_AT (a fixture or "X Y Z": NPCs on a network within 40 m, that
# network not yet known to the save; default h11-basement, testing.md
# "Fixtures"). A network once pulsed is known until the save is loaded again:
# a second run in the same game says so and fails.
# The other way (a partner's pulse drawn from our copy of the device):
# comms-network, passed.
# To look at: the beams from the NPC to its network's devices.
ensure host
cmd god on
at "${COMMS_AT:-h11-basement}"
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
expect 'comms: link with tandem-peer: [0-9] -> 3' 40
mark
await_report 30 'comms: scan: an NPC ' comms scan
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
