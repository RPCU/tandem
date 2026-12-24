# As host: down with a partner up, a note counts down the seconds before our V gets up by itself, on screen, before a bright sky and at night; it goes as the partner's revive begins and stays gone once our V is up
# shellcheck shell=bash disable=SC2317,SC2154
ensure host
# (--revive 60: the mock begins its revive 60 s after our V goes down.)
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --revive 60 --skip-answer yes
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
expect 'revive: nobody reviving us: 1[12][0-9] s before we get up beside tandem-peer, said on screen' 5
# To look at: "BACK UP BESIDE TANDEM-PEER IN N S", light on dark, the seconds
# largest, whole, under the game's warning line and not touching it. The
# first picture has that line whole ("YOU ARE DOWN. TANDEM-PEER CAN REVIVE
# YOU"); 5 s after it came the game folds it away, its text cut meanwhile
# (the 2026-12-24 picture).
pause 2 # settle: the game's warning line unfolded, read whole
shot revive-countdown-notice
pause 5 # settle: the warning line folded away again
shot revive-countdown
# Four readings of the line itself, 12 s apart: each less than the one
# before, by the time between them (3 s at most off: a query's round trip).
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
shot revive-countdown-later
reject 'revive: our V is out'
# Gone as the revive begins, and still once our V is up.
expect 'revive: tandem-peer is reviving us' 40
await_value line = none 3 revive note
expect 'revive: revived by tandem-peer' 20
expect 'revive: our V is up at 40 %' 15
query line revive note
expect_value "$line" = none
# At night, and the longest name (16 of the widest letter) in both languages:
# on one line between the party list and the minimap (2600 of 3840).
to_hour 23
mark
cmd revive fresh
expect 'revive fresh: no recent revive' 5
cmd revive down
expect 'revive: our V is down \(revivable\)' 10
pause 8 # settle: the warning line folded away again
shot revive-countdown-night
for language in english french; do
  cmd revive note WWWWWWWWWWWWWWWW "$language"
  expect 'revive note: names W+' 5
  pause 2 # settle: the line is written once a second
  query wide revive wide
  expect_value "$wide" '>' 500
  expect_value "$wide" '<' 2600
  shot "revive-countdown-$language"
done
cmd revive note off
reject 'watchdog: game thread silent'
