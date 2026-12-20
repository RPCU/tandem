# A host whose seal key changed: its key pinned at the first join, the next join with another key refused in words
# shellcheck shell=bash disable=SC2317,SC2154
# session.md, "Encryption and IPv6": a guest pins the key its join proved
# (recent.txt's seal:); a host at that address with another key is refused
# (net::kSealKeyChanged) and the Join list offers to forget the old key.
# The mock player's default key is the same every run: the pin this leaves
# is the one every other scenario's mock host has.
ensure host
game_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
here=$(ip -4 -o route get "$game_ip" | awk '{ for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1) }')
peer host --mode front --body male
cmd coop address "$here"
expect 'in the session as player [0-9]+' 20
expect 'session: sealed with the host at' 10
cmd coop leave
expect 'coop: left the session' 10
mark
pkill -x tandem-peer
# The same address, another key.
peer host --mode front --body male --seal-key 0101010101010101010101010101010101010101010101010101010101010101
cmd coop address "$here"
expect "session ended: the host.s game has another key than the one this game knows for it" 20
reject 'in the session as player'
# Back to hosting, as the role wants it.
mark
pkill -x tandem-peer
cmd coop host
expect 'session: starting as host' 20
