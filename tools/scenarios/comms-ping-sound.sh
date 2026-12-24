# A partner's mark on an enemy sounds from that enemy: the mock player pings the nearest shared NPC; two other sounds after it, to compare (a person listens: which side, how far)
# shellcheck shell=bash disable=SC2317
ensure host
at test-field
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode mirror --body female --ping 4
expect 'joined \(player [0-9]+' 20
# (Its round: a spot, the nearest shared NPC, the same as a danger, a rest.)
expect 'comms: showing ping [0-9]+ of tandem-peer .* on the entity' 60
happened "$(since | grep -cE 'comms: showing ping [0-9]+ of tandem-peer .* on the entity' || true)" "mark of the partner's on an enemy"
expect 'comms: ping [0-9]+ heard from its entity \(quickhack_ping, [0-9]+ m\)' 5
# Others to compare by ear, each on the next round.
for sound in quickhack_reboot_optics dev_surveillance_camera_detect; do
  mark
  cmd comms sound "$sound"
  expect "comms: ping [0-9]+ heard from its entity \\($sound, [0-9]+ m\\)" 40
done
cmd comms sound
reject 'watchdog: game thread silent'
