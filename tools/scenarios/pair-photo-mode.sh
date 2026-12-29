# Two games side by side: each V in turn opens photo mode and closes it; its double is not shown to the other, whose game stays in the session and runs on
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regions.md §10: the double photo mode poses was announced as an NPC; as it went,
# the partner's game took its own V for gone and froze (3 of 3, 2026-12-29).
# To look at: photo-by-*: photo mode on one screen; the other shows one V there, not two.
ensure host
at kabuki-east-road
partner_join
pat "$(spot kabuki-east-road | awk '{ print $1 + 3, $2 + 3, $3, $4 }')"
pause 5 # settle: the street's people come round the two Vs
for who in host partner; do
  mark
  pmark
  # The other V looks at the one who poses, for the picture.
  if [ $who = host ]; then aim_at_partner partner; else aim_at_partner ours; fi
  # N opens photo mode, Esc closes it.
  if [ $who = host ]; then
    $game key 49 >/dev/null
    expect 'activities: our V is busy in photo mode' 10
    expect_partner 'activities: player 1 is busy in photo mode' 10
  else
    pgame key 49 >/dev/null
    expect_partner 'activities: our V is busy in photo mode' 10
    expect 'activities: player [0-9]+ is busy in photo mode' 10
  fi
  pause 5 # measure: time-based: its double was announced 0.7 s after
  shotpair "photo-by-$who"
  if [ $who = host ]; then
    $game key 1 >/dev/null
    expect_partner 'activities: player 1 is busy nothing \(was in photo mode\)' 10
  else
    pgame key 1 >/dev/null
    expect 'activities: player [0-9]+ is busy nothing \(was in photo mode\)' 10
  fi
  pause 5 # measure: time-based: the other game went 0.7 s after
  happened 1 "photo mode of the $who, opened and closed"
  reject 'left the game'
  reject_partner 'left the game'
  reject 'campaign: a world loaded'
  reject_partner 'campaign: a world loaded'
  query alive world sim
  pquery palive world sim
  pause 2 # measure: time-based: the clock is read twice
  query later world sim
  pquery plater world sim
  expect_changed "$alive" "$later" up
  expect_changed "$palive" "$plater" up
done
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
