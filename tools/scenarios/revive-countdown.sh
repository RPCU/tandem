# As host: down with a partner up, the game's warning bar counts down the seconds before our V gets up by itself, before a bright sky and at night; it goes as the partner's revive begins and stays gone once our V is up
# shellcheck shell=bash disable=SC2317,SC2154
ensure host
# (--revive 90: the mock begins its revive 90 s after our V goes down.)
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --revive 90 --skip-answer yes
expect 'joined \(player [0-9]+' 20
# to_hour HOUR: a shared time skip to it, the mock agreeing.
to_hour() {
  local now skip
  query now hour
  skip=$((($1 - now + 24) % 24))
  [ "$skip" != 0 ] || return 0
  mark
  cmd skip ask "$skip"
  expect 'activities: time skip [0-9]+ of player 1 ended: applied' 20
  pause 3 # settle: the sky drawn at the new hour
}
# By day, V looking at the open sky (test-field, facing north).
at test-field
to_hour 14
mark
cmd revive fresh
expect 'revive fresh: no recent revive' 5
staged
cmd revive down
expect 'revive: our V is down \(revivable\)' 10
# To look at: the game's warning bar, first "YOU ARE DOWN. TANDEM-PEER CAN
# REVIVE YOU", then, once that folded away, "YOU ARE DOWN. UP BESIDE
# TANDEM-PEER IN N S", whole, its seconds changing with no blink or sound.
pause 2 # settle: the bar unfolded
shot revive-countdown-notice
expect 'revive: nobody reviving us: 1[01][0-9] s before we get up beside tandem-peer, said on screen' 15
pause 2 # settle: the bar unfolded with our line
texts_apart bar name
shot revive-countdown
# Four readings of the line itself, 12 s apart: each less than the one
# before, by the time between them (3 s at most off: a query's round trip).
happened "$(since | grep -c 'revive: our V is down (revivable)' || true)" 'time our V was down with nobody reviving it'
last='' read_at=0
for _ in 1 2 3 4; do
  query line revive note
  now=$SECONDS
  # (The last number: the partner's name may hold one.)
  left=$(grep -oE '[0-9]+' <<<"$line" | tail -1 || true)
  [ -n "$left" ] || fail "no seconds in the line on screen: '$line'"
  if [ -n "$last" ]; then
    expect_value "$left" '<' "$last"
    expect_value "$((last - left - (now - read_at)))" '<=' 3
    expect_value "$((last - left - (now - read_at)))" '>=' -3
  fi
  last=$left read_at=$now
  pause 12 # settle: the measurement: the time the count must lose
done
texts_apart bar name
shot revive-countdown-later
# Raised once in all that time: its sound and unfolding once, not a second.
expect_value "$(since | grep -cF 'down bar: raised' || true)" = 1
reject 'revive: our V is out'
# Gone as the revive begins, and still once our V is up.
expect 'revive: tandem-peer is reviving us' 40
await_value line = none 3 revive note
expect 'revive: revived by tandem-peer' 20
expect 'revive: our V is up at 40 %' 15
query line revive note
expect_value "$line" = none
# At night, and the longest name (16 of the widest letter) in both languages:
# the bar wraps it.
to_hour 23
mark
cmd revive fresh
expect 'revive fresh: no recent revive' 5
cmd revive down
expect 'revive: our V is down \(revivable\)' 10
expect 'revive: nobody reviving us: 1[01][0-9] s before we get up beside tandem-peer, said on screen' 15
pause 2 # settle: the bar unfolded with our line
texts_apart bar name
shot revive-countdown-night
for language in english french; do
  cmd revive note WWWWWWWWWWWWWWWW "$language"
  expect 'revive note: names W+' 5
  pause 2 # settle: the line is written once a second
  query line revive note
  expect_value "$line" '~' 'W{16}'
  texts_apart bar name
  shot "revive-countdown-$language"
done
cmd revive note off
reject 'watchdog: game thread silent'
