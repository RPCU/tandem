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
built=$(since | grep -cE 'puppet [0-9]+: controller handed to the engine' || true)
expect_peer 'look change: our look sent again, [0-9]+ body keys instead of [0-9]+' 30
expect 'player [0-9]+: their look changed: its body built again for it' 15
# The new body stands there, dressed: one more controller, one more look.
again=0
for _ in $(seq 1 40); do
  again=$(since | grep -cE 'puppet [0-9]+: controller handed to the engine' || true)
  [ "$again" -le "$built" ] || break
  sleep 0.5
done
expect_value "$again" '>' "$built"
looks=$(since | grep -cE 'player [0-9]+: their look \([1-9][0-9]* keys scheduled' || true)
expect_value "$looks" '>=' 2
pause 5 # settle: a second rebuild for the same look would come within the look's retries
at_most 1 'player [0-9]+: their look changed: its body built again for it'
shot look-changed-after
reject 'watchdog: game thread silent'
