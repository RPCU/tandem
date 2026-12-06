# As the host, a guest's thrown knife, then axe, flies on our game from its puppet's hand, sticks where the real one stuck, goes when its owner picks the real one up, and hurts nobody here
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-29 (sweep)
# combat-coverage.md ("Thrown knives and axes"; "Throws": a copy from the
# puppet's knife, `Throw` Knife; it refuses every pickup and goes at its
# owner's). The mock player holds the blade (Items.Base_Knife,
# Items.Base_Axe: vanilla's bases, their projectile template the copy's)
# and throws it straight 10 m ahead.
# To look at: the blade leaving the puppet's hand and sticking (no pickup
# prompt on it), then gone.
ensure host
query before health
for kind in knife axe; do
  mark
  peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --throw 8 --throw-kind "$kind"
  expect 'puppet [0-9]+: controller handed to the engine' 40
  expect_peer "we throw $kind [0-9]+ \\(Items\\.Base_[A-Za-z]+\\)" 20
  expect "throws: player [0-9]+'s throw [0-9]+ \\(kind 1\\) flies here" 10
  expect_peer "our $kind [0-9]+ sticks" 5
  expect "throws: player [0-9]+'s throw [0-9]+ ended here \\(1\\)" 10
  shot "combat-throw-$kind-stuck"
  # Its owner picks it up: the copy goes.
  expect_peer "our $kind [0-9]+ picked up again" 10
  reject 'its stuck copy went before its owner.s pickup'
  expect "throws: player [0-9]+'s throw [0-9]+ ended here \\(2\\)" 10
  reject "throws: player [0-9]+'s throw [0-9]+ \\(Items\\.Base_[A-Za-z]+\\) not shown"
  reject 'throws: no projectile template'
  reject 'its copy never seen'
  reject 'outcomes: [0-9]+ struck by player'
  pkill -x tandem-peer
  pause 3 # settle: the guest gone before the next join; after the last, nothing may hurt our V
done
# Nothing hit our V: its health is where it was, its lowest too.
query after health
expect_changed "$before" "$after" same
query lowest health low
expect_value "$lowest" '>=' "$before"
reject 'watchdog: game thread silent'
