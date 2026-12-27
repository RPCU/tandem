# Two games, no styled arms: noon, then nearly a whole day skipped by both players' word, a still a second for 20 s on both: is a screen white after such a skip without anything of ours on it?
# shellcheck shell=bash disable=SC2154
# needs two games
# (The control of pair-arms-colours' white screen, 2026-12-27 16:53: the clock
# went from 12:29 to the next noon and the host's screen was white 11 s later.)
# Only commands every build has: it runs on one without the arms' colours too.
lit() {
  local white
  white=$(magick "$out/$1.png" -alpha off -channel RGB -fx 'r > 0.97 && g > 0.97 && b > 0.97 ? 1 : 0' \
    -colorspace gray -format '%[fx:round(100*mean)]' info: 2>/dev/null || echo -1)
  [ "$white" -lt 60 ] || whites+=" $1 ($white %)"
}
whites=''
# skipped HOURS: both say yes.
skipped() {
  mark
  pmark
  cmd skip ask "$1"
  expect_partner 'activities: player 1 asks to skip [0-9]+ -> [0-9]+ s' 10
  pcmd skip accept
  expect 'activities: time skip [0-9]+ of player 1 ended: applied' 15
}
ensure host
partner_join
cmd weather mod 24h_weather_sunny
pcmd weather mod 24h_weather_sunny
query hour hour
[ "$hour" = 12 ] || skipped $(((36 - hour) % 24))
pause 40 # settle: the light of noon
shotpair noon-twice-before
lit noon-twice-before
lit noon-twice-before-partner
skipped 23
for i in $(seq 1 20); do
  shotpair "noon-twice-$i"
  lit "noon-twice-$i"
  lit "noon-twice-$i-partner"
done
[ -z "$whites" ] || fail "white:$whites"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
