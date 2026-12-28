# Two games, a glamdoc's style on both Vs: each sees the other's arms in the other's own two colours and its own in its own, the same brand on both first, then two brands
# shellcheck shell=bash disable=SC2154
# needs two games
# (players.md "Arm cyberware".) To look at: pair-arms-colours-same and
# -brands, and -partner of each (that game's view): the other V 2 m ahead with
# gorilla arms out, its plates in ITS two colours (the note has all four), our
# own fists in ours. Bare metal and skin as ever.
# lit NAME: that picture is no white screen (the host's was, 11 s after a jump
# to noon, 2026-12-27): most of it at the top of every colour fails.
lit() {
  local white
  white=$(magick "$out/$1.png" -alpha off -channel RGB -fx 'r > 0.97 && g > 0.97 && b > 0.97 ? 1 : 0' \
    -colorspace gray -format '%[fx:round(100*mean)]' info: 2>/dev/null || echo -1)
  [ "$white" -lt 60 ] || fail "$1: $white % of the screen is white"
}
ensure host
partner_join
cmd weather mod 24h_weather_sunny
pcmd weather mod 24h_weather_sunny
cmd test noon # the host's clock, both games'
pause 15      # settle: the light of noon, from whatever hour it was
query here position
read -r hx hy hz hyaw <<<"$here"
pat "$(awk -v x="$hx" -v y="$hy" -v z="$hz" -v w="$hyaw" 'BEGIN { r = w * atan2(0, -1) / 180
  printf "%.2f %.2f %.2f %.1f", x - 2 * sin(r), y + 2 * cos(r), z, w + 180 }')"
cmd test arms Items.StrongArms
pcmd test arms Items.StrongArms
expect 'test arms: Items.StrongArms .* installed and drawn' 20
expect_partner 'test arms: Items.StrongArms .* installed and drawn' 20
# styles NAME OURS THEIRS: "N A B" each, and the picture of both. (A style that
# is worn already says nothing new on the other's game.)
ours_on=''
styles() {
  mark
  pmark
  # (A style changes once the arms are away: `test style` waits for it.)
  cmd test arms holster
  pcmd test arms holster
  # shellcheck disable=SC2086 # three words
  cmd test style strongarms $2
  # shellcheck disable=SC2086
  pcmd test style strongarms $3
  expect 'test style: strongarms [0-9]+ on, its colours [0-9]+ and [0-9]+' 12
  expect_partner 'test style: strongarms [0-9]+ on, its colours [0-9]+ and [0-9]+' 12
  cmd test arms Items.StrongArms
  pcmd test arms Items.StrongArms
  expect 'arm tint: a0_005_[mw]a__strongarms_l.* in [0-9a-f]+ and [0-9a-f]+: [1-9][0-9]* of' 40
  [ "$2" = "$ours_on" ] || expect_partner 'arm tint: a0_005_[mw]a__strongarms_l.* in [0-9a-f]+ and [0-9a-f]+: [1-9][0-9]* of' 40
  note "$1: ours $(since | grep -aoE 'its colours [0-9]+ and [0-9]+' | tail -1), the partner's $(psince | grep -aoE 'its colours [0-9]+ and [0-9]+' | tail -1)"
  if [ "$1" = same ]; then
    # The first styled arms of the session: a still a second for 15 s, none
    # white (the host's was at 16:53:59, 2026-12-27, once).
    local i
    for i in $(seq 1 15); do
      shotpair "pair-arms-colours-first-$i"
      lit "pair-arms-colours-first-$i"
      lit "pair-arms-colours-first-$i-partner"
      pause 0.5 # settle: some time between two stills
    done
  fi
  pause 3 # settle: the new arms out on both
  aim_at_partner ours
  aim_at_partner partner
  shotpair "pair-arms-colours-$1"
  lit "pair-arms-colours-$1"
  lit "pair-arms-colours-$1-partner"
  ours_on=$2
}
styles same "${OURS:-0 0 1}" "${THEIRS:-0 2 3}"
styles brands "${OURS:-0 0 1}" "${OTHER:-3 0 1}"
cmd test arms holster
pcmd test arms holster
cmd test style off
pcmd test style off
expect 'test style: none' 12
expect_partner 'test style: none' 12
reject 'engine: .*arm tint off'
reject_partner 'engine: .*arm tint off'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
