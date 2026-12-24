# A partner's look changes in the session (as after a mirror or a ripperdoc): its puppet gets a new body dressed once, never the new parts over the old ones
# shellcheck shell=bash disable=SC2317,SC2154
# The mock player sends another body look 12 s after it joined (--look-change:
# its last body key left out). What a person does at our own mirror, and our
# look sent again: look-mirror.
# To look at (look-changed-before, -after): one head, one hair, two arms, in
# the same clothes.
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male --look random --seed 7 --look-change 12
expect 'joined \(player [0-9]+' 20
expect 'player [0-9]+: their look \([1-9][0-9]* keys scheduled' 30
# (Without a real V's body keys on this machine the mock wears a stand-in and
# has nothing to change: looks/male.keys, saved from any V it once heard.)
reject_peer 'look change: no body keys'
shot look-changed-before
# The body it wears its first look on.
expect 'look: entity [0-9a-f]+ dressed \([1-9][0-9]* keys\)' 10
first=$(since | grep -oE 'look: entity [0-9a-f]+ dressed' | tail -1 | awk '{ print $3 }')
expect_peer 'look change: our look sent again, [0-9]+ body keys instead of [0-9]+' 30
keys=$(tail -n +$((peer_mark + 1)) "$peer_log" | sed -nE 's/.*look change: our look sent again, ([0-9]+) body keys.*/\1/p' | tail -1)
expect 'player [0-9]+: their look changed: its body built again for it' 15
# Its look comes on the new body half a second after the body itself (0.47 s
# on 2026-12-24, when both were counted at once): waited for, by its own
# number of keys.
expect "player [0-9]+: their look \($keys keys scheduled" 20
expect "look: entity [0-9a-f]+ dressed \($keys keys\)" 10
pause 5 # settle: a second rebuild for the same look, or the look given twice, would come within the look's retries
# From the change on: one new body, given one look, dressed once.
synced
after=$(since | sed -n '/their look changed: its body built again for it/,$p')
count() { grep -cE "$1" <<<"$after" || true; }
expect_value "$(count 'their look changed: its body built again for it')" = 1
expect_value "$(count 'puppet [0-9]+: controller handed to the engine')" = 1
expect_value "$(count 'player [0-9]+: their look \([0-9]+ keys scheduled')" = 1
expect_value "$(count 'look: entity [0-9a-f]+ dressed \(')" = 1
# Never on the old body: the new look over the old one.
second=$(grep -oE 'look: entity [0-9a-f]+ dressed' <<<"$after" | awk '{ print $3 }')
expect_value "$second" != "$first"
shot look-changed-after
reject 'watchdog: game thread silent'
