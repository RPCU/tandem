# As the host, every kind of a guest's grenade (flash, smoke, EMP, incendiary, biohazard, recon, cutting, sticky) flies on our game from its puppet, ends where the real one did and hurts nobody here
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-29 (sweep)
# combat-coverage.md rows: flash and smoke, recon, cutting and piercing,
# sticky and homing, grenades (status effects: the guest's own game's, its
# proxies' share an NpcEffect; nothing of a copy lands here).
# To look at: each grenade's own flight and effect (the flash's glare, the
# smoke's cloud, the lasers) from the puppet's hand (combat-throw-kinds-*).
# Friendly fire off: what a copy does here must be nothing at all.
ensure host friendly_fire=off
# Our V's health from here, and its lowest since: a copy's blast or status
# never reaches it (friendly fire off).
query before health
for item in Items.GrenadeFlashRegular Items.GrenadeSmokeRegular Items.GrenadeEMPRegular \
  Items.GrenadeIncendiaryRegular Items.GrenadeBiohazardRegular Items.GrenadeReconRegular \
  Items.GrenadeCuttingRegular Items.GrenadeFragSticky; do
  mark
  peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --throw 6 --throw-item "$item"
  expect 'puppet [0-9]+: controller handed to the engine' 40
  expect_peer "we throw grenade [0-9]+ \\($item\\)" 20
  expect "throws: player [0-9]+'s grenade [0-9]+ \\($item\\) launched from their puppet" 10
  expect_peer 'our grenade [0-9]+ explodes' 10
  expect "throws: player [0-9]+'s throw [0-9]+ ended here \\(0\\)" 10
  reject "throws: player [0-9]+'s throw [0-9]+ \\($item\\) not shown"
  reject 'its copy gone before its end'
  # Its explosion's hits and effects come from a remote V's puppet: never
  # applied here.
  reject 'outcomes: [0-9]+ struck by player'
  shot "combat-throw-kinds-${item#Items.Grenade}"
  pkill -x tandem-peer
  pause 3 # settle: the guest gone before the next join; after the last, nothing may hurt our V
done
cmd throws report
expect 'throws: ours in flight 0, .*; copies here [0-9]+, put back on their real path [0-9]+; stale throws dropped 0' 5
# Nothing hit our V: its health is where it was, its lowest too.
query after health
expect_changed "$before" "$after" same
query lowest health low
expect_value "$lowest" '>=' "$before"
reject 'watchdog: game thread silent'
