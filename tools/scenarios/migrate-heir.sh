# As a guest: the mock host vanishes (no goodbye) with our game its only heir: our game hosts at once in its own world, and a second mock player that was its guest joins us
# shellcheck shell=bash disable=SC2317
ensure join
peer host --mode idle --body male --vanish-at 25
expect 'in the session as player' 30
address=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
expect_peer 'vanishing \(--vanish-at\)' 40
expect 'session ended: the host is gone' 15
expect 'host migration: the host vanished and we are its heir: hosting this world' 5
expect 'coop notice: The host is gone: you host the session now' 5
# Our game hosts on its own port: a mock player joins it there.
peer2 join "$address:27450" --mode mirror --body female --name after
expect 'after joined \(player [0-9]+' 30
reject 'watchdog: game thread silent'
