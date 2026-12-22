# As the host, our V and the mock guest's puppet are seen by a detection multiplier x1.2 while two play (stealth scaling, the host's rule), and our V's is vanilla's again once the guest left
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# stealth.md, "Stealth scaling": the multiplier of the visible object our
# NPCs see each V by, Visibility x (1 + 0.2 per extra player).
ensure host stealth_scaling=on
# Alone: x1, our V's as vanilla's.
cmd stealth scale
expect 'stealth scale: rule (on|off), 1 players, detection x1; our V: .*held yes' 10
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --name peer-a
expect 'peer-a joined \(player [0-9]+' 20
expect_peer "the session's rules: .*stealth scaling on" 30
expect 'stealth: detection x1\.20? for 2 players \(stealth scaling on\)' 20
await_puppet 20
# Given at every check (the engine cannot read it back: its getter writes a
# byte, research engine/stealth.md §13.255).
sleep 2
mark
cmd stealth scale
expect 'stealth scale: rule on, 2 players, detection x1\.20?; our V: Visibility [0-9.]+, given [0-9.]+, held yes' 10
expect "stealth scale: player [0-9]+'s puppet: .*held yes" 10
note "$(since | grep -E 'stealth scale: ' | tail -2)"
# The guest leaves: x1, our V's multiplier its Visibility again.
mark
pkill -x tandem-peer || true
expect 'stealth: detection x1 for 1 players' 40
expect "stealth: our V seen as vanilla's again" 10
mark
cmd stealth scale
expect 'stealth scale: rule on, 1 players, detection x1; our V: .*held yes' 10
reject 'watchdog: game thread silent'
