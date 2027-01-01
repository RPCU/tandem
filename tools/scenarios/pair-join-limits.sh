# Two games: "Join NAME" by the player's choice has no limits: beside one that fights, one past guards, and again at once
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# travel.md ("A join has no limits"). The fight and the guards are said by the
# host's game (`presence pretend`: 4 a fight, 32 past guards).
ensure host
partner_join
# Our V in the street outside the Kabuki bar; the partner's 690 m off.
at "${HOST_AT:-barman-out}"
for flags in 4 32; do
  pat "${PARTNER_AT:-niwaki-plaza}"
  cmd presence pretend "$flags"
  expect "presence: \\(test\\) our V said with flags $flags" 5
  pause 1 # settle: the flags reach the partner (no line of its says so)
  pmark
  pcmd regroup choose Nova
  expect_partner 'travel: arrived next to Nova' 90
done
cmd presence pretend off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
