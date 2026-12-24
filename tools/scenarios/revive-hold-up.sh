# Down with a partner up: from 20 s on, the phone's real key held 2 s gets our V up beside them; not before, not by a shorter hold, and the phone never opens
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-24 (instance c)
ensure host
at test-field
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
cmd revive fresh
expect 'revive fresh: no recent revive' 5
staged
mark
cmd revive down
expect 'revive: our V is down \(revivable\)' 10
# Too early: held 3 s in the first 20 (key 20: T, the phone's by default).
pause 4 # settle: the fall over, the death state on
$game hold 3 20 >/dev/null
query open phone open
expect_value "$open" = no
reject 'revive: the key held'
expect "revive: a hold of the phone's key gets our V up sooner: offered" 25
# To look at: the game's hint with the key, "Hold: get up beside tandem-peer".
pause 2 # settle: the hint drawn
query line revive note
expect_value "$line" '~' ', or hold the phone key$'
texts_apart bar name
shot revive-hold-up-hint
pause 2 # settle: the same hint 2 s later: still fading in at first, or as dim as that
shot revive-hold-up-hint-later
# The bar's longest: a name of 16 of the widest letter, in both languages. To
# look at: read at a glance, nothing cut, over no other text.
for language in english french; do
  cmd revive note WWWWWWWWWWWWWWWW "$language"
  expect 'revive note: names W+' 5
  pause 2 # settle: the line is written once a second
  query line revive note
  expect_value "$line" '~' 'W{16}.*, (or hold the phone key|ou maintenez la touche du téléphone)$'
  texts_apart bar name
  shot "revive-hold-up-$language"
done
cmd revive note off
expect 'revive note: names who is up' 5
# Let go too soon: nothing.
$game hold 1 20 >/dev/null
pause 1 # settle: the release heard
reject 'revive: the key held'
query open phone open
expect_value "$open" = no
$game hold 2.6 20 >/dev/null
expect 'revive: the key held: up beside tandem-peer now, [0-9]+ s sooner' 5
happened 1 'fall with a partner up, the hold offered'
expect 'revive: the hold is no longer offered' 5
expect 'revive: our V is out' 5
query open phone open
expect_value "$open" = no
expect 'revive: our V is up at 40 %' 45
# Up: the key is the phone's again.
pause 3 # settle: our V standing, the phone allowed
$game hold 0.8 20 >/dev/null
await_value open = yes 5 phone open
shot revive-hold-up-phone
$game hold 0.2 1 >/dev/null
reject 'watchdog: game thread silent'
