# Two games: the partner's sky is ours by where it is, not by the weather it goes to: at once as it joins and after a load of its own, and through a change of ours at our pace
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# world.md, "Weather". The fog of pair-car-paint (2026-12-27): the partner's
# own weather was changing to ours as it joined, and its street stayed in the
# fog for a minute more. Played here by `weather mod NAME over S`.
# To look at: one sky on both screens in each pair of stills.
# sky_same LABEL: both games go to one state, each as far (15 % at most).
sky_same() {
  local ours theirs
  query ours sky
  pquery theirs sky
  note "$1: our sky $ours, the partner's $theirs"
  awk -v a="$ours" -v b="$theirs" 'BEGIN { split(a, x); split(b, y); d = x[2] - y[2]; exit !(x[1] == y[1] && x[1] != "none" && d <= 15 && d >= -15) }' ||
    fail "$1: another sky on the partner's game"
}
# sky_under_way NAME: the partner's own weather is changing to NAME, 10 to 40 %
# there by its own word, within 40 s.
sky_under_way() {
  local at='' start=$SECONDS
  while ((SECONDS - start < 40)); do
    pquery at sky
    ! awk -v a="$at" -v to="$1" 'BEGIN { split(a, x); exit !(x[1] == to && x[2] >= 10 && x[2] <= 40) }' || return 0
    sleep 1 # settle: a change of 120 s, asked where it is once a second
  done
  fail "the partner's own weather is not on its way to $1 ($at): the case is not played"
}
ensure host
partner_join
# Out again, its own weather put on its way to ours; in again.
pcmd coop leave
expect 'player [0-9]+ left' 13
cmd weather mod 24h_weather_sunny
pmark
pcmd weather mod 24h_weather_fog
expect_partner 'weather mod: 24h_weather_fog set as a mod would .true.' 5
pcmd weather mod 24h_weather_sunny over 120
expect_partner 'weather mod: 24h_weather_sunny set as a mod would .true.' 5
sky_under_way 24h_weather_sunny
mark
pmark
pcmd coop join "127.0.0.1:$game_port"
expect_partner 'in the session as player [0-9]+' 30
expect 'joined \(player [0-9]+' 15
expect_partner 'world: the host.s sky laid: 24h_weather_sunny 100 % there .ours was 24h_weather_sunny [1-5][0-9] % there' 15
sky_same join
happened 1 'partners in a change of weather as they joined'
shotpair pair-weather-join
# A change of ours, met in its middle: as fast there as here.
pmark
cmd weather mod 24h_weather_fog over 90
expect_partner 'world: the host.s sky laid: 24h_weather_fog [0-9]+ % there, from 24h_weather_sunny over 90 s' 15
pause 20 # the change goes on, on both
sky_same change
shotpair pair-weather-change
# The partner loads its save in the middle of it: its save's sky is not ours.
pmark
pcmd test reload
expect_partner 'world: the host.s sky laid: 24h_weather_fog [0-9]+ % there' 120
pause 12 # one more word of ours, of now
sky_same load
shotpair pair-weather-load
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
