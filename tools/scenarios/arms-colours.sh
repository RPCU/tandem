# A partner with a glamdoc's arms in colours of its own, green and magenta, while the scene's pair says blue and yellow: the plates in the partner's colours, no blue nor yellow on them; another pair on the next partner; nothing done for a partner without a style; all let go once they left
# shellcheck shell=bash disable=SC2154
# regression: passed in game 2026-12-27 (349c0a628)
# (players.md "Arm cyberware"; research appearance.md §13.532.) The scene's
# pair stands for our own V's style (`test scene`). To look at
# (arms-colours-*), the Mox's fists 2 m away: `own` green and magenta where
# the game puts them, `other` red and white, `plain` the usual dark plates;
# never blue or yellow, bare metal and skin as ever. The colours are judged
# by the pixels too.
# share NAME CONDITION: that picture's middle, pixels in 100,000 that meet it;
# -1: no picture or no ImageMagick to read it (a rehearsal's), said below.
share() {
  magick "$out/arms-colours-$1.png" -gravity center -crop 40%x80%+0+0 +repage -alpha off -channel RGB \
    -fx "$2 ? 1 : 0" -colorspace gray -format '%[fx:round(100000*mean)]' info: 2>/dev/null || echo -1
}
# lit NAME: that picture is no white screen (the host's was, 11 s after a jump
# to noon, 2026-12-27): most of it at the top of every colour fails.
lit() {
  local white
  white=$(magick "$out/$1.png" -alpha off -channel RGB -fx 'r > 0.97 && g > 0.97 && b > 0.97 ? 1 : 0' \
    -colorspace gray -format '%[fx:round(100*mean)]' info: 2>/dev/null || echo -1)
  [ "$white" -lt 60 ] || fail "$1: $white % of the screen is white"
}
# (Not the purple of the partner's coat, which a looser one counted: 2026-12-27.)
magenta='r > 0.65 && b > 0.65 && g < 0.45 * r && g < 0.45 * b'
blue='b > 0.45 && r < 0.5 * b && g < 0.5 * b'
ensure host
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
cmd weather mod 24h_weather_sunny
cmd test noon
pause 15 # settle: the light of noon, from whatever hour it was
cmd test arms holster
cmd test scene 255 16776960
expect "test style: the scene's pair is 255 and 16776960" 5
joins() { # ARGS...
  mark
  peer join "$address" --mode front --body male --look random --seed 7 --arms gorilla --ahead 2 "$@"
  expect "arms: player [0-9]+'s Items.StrongArms on its body: [1-9][0-9]* keys" 40
}
shown() {
  pause 3 # settle: the arms out, their picture on them
  # Held back until its picture is there, then drawn: the four parts of its
  # hands (they stayed off for good, 2026-12-27).
  local on_it=''
  query on_it arms
  grep -qE '^Items.StrongArms own 0 hands [4-9]' <<<"$on_it" || fail "its drawn arms are not all there: $on_it"
  aim_at_partner ours tandem-peer
  shot "arms-colours-$1"
  lit "arms-colours-$1"
}
leaves() {
  pkill -x tandem-peer || true
  expect 'marker: player [0-9]+ removed' 45
}
joins --arms-style brand
expect 'arm tint: a picture of 512x512 in 00ff00 and ff00ff' 15
expect 'arm tint: a0_005_ma__strongarms_l of default in 00ff00 and ff00ff: [1-9][0-9]* of 18 materials' 5
shown own
seen=$(share own "$magenta") scene=$(share own "$blue")
note "the partner's own: $seen magenta, $scene of the scene's blue (-1: not judged)"
[ "$seen" = -1 ] || [ "$seen" -ge 10 ] || fail "the partner's magenta is not on its plates ($seen)"
[ "$scene" -le 5 ] || fail "the scene's blue is on the partner's plates ($scene)"
leaves
expect 'arm tint: nobody wears [0-9a-f]+ and [0-9a-f]+: let go, 0 picture' 15
joins --arms-style brand --arms-colours FF0000,FFFFFF
expect 'arm tint: a0_005_ma__strongarms_l of default in ff0000 and ffffff: [1-9][0-9]* of 18 materials' 15
shown other
[ "$(share other "$magenta")" -le 5 ] || fail "the last partner's magenta is on this one's plates"
[ "$(share other "$blue")" -le 5 ] || fail "the scene's blue is on this partner's plates"
leaves
expect 'arm tint: nobody wears [0-9a-f]+ and [0-9a-f]+: let go, 0 picture' 15
# No style: nothing is made.
joins --arms-style plain
shown plain
reject 'arm tint:'
leaves
cmd test style off
happened 2 "partners' styled arms in their own colours"
reject 'watchdog: game thread silent'
