# As host: down with a partner up, a note counts down the seconds before our V gets up by itself, on screen; it goes as the partner's revive begins and stays gone once our V is up
# shellcheck shell=bash disable=SC2317,SC2154
ensure host
# (--revive 60: the mock begins its revive 60 s after our V goes down.)
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --revive 60
expect 'joined \(player [0-9]+' 20
cmd revive fresh
expect 'revive fresh: no recent revive' 5
staged
cmd revive down
expect 'revive: our V is down \(revivable\)' 10
expect 'revive: nobody reviving us: 1[12][0-9] s before we get up beside tandem-peer, said on screen' 5
# To look at: "UP BESIDE TANDEM-PEER IN N S IF NOBODY REVIVES YOU" near the
# top, whole, clear of the notice line; in the second picture, less.
pause 5 # settle: the "You are down" notice gone before the screenshot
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
reject 'watchdog: game thread silent'
