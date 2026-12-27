# Whether a partner's styled arms take two colours of their own, given to their mesh's material by a command, while the scene's pair says others
# shellcheck shell=bash disable=SC2154
# (The first look at engine/armtint.hpp, before anything is built on it.)
# To look at (arm-tint-*), the Mox's fists 2 m away: `scene` green and magenta,
# the scene's pair; `own` blue and yellow, the material's own; `back` red and
# white, asked again on a body already in ours. The rest of the partner and
# our own hands the same in all. `one`: the plates blue
# alone, no green nor magenta left (their mask black): whether a material of
# ours is drawn at all.
# share NAME CONDITION: that picture's middle, pixels in 10,000 that meet it.
share() {
  magick "$out/arm-tint-$1.png" -gravity center -crop 40%x80%+0+0 +repage -alpha off -channel RGB \
    -fx "$2 ? 1 : 0" -colorspace gray -format '%[fx:round(10000*mean)]' info:
}
magenta='r > 0.45 && b > 0.45 && g < 0.6 * r && g < 0.6 * b'
blue='b > 0.45 && r < 0.5 * b && g < 0.5 * b'
ensure host
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
cmd weather mod 24h_weather_sunny
cmd test arms holster
pause 4 # settle: our hands empty
peer join "$address" --mode front --body male --look random --seed 7 --arms gorilla --arms-style brand --ahead 2
expect "arms: player [0-9]+'s Items.StrongArms on its body: [1-9][0-9]* keys" 40
expect "arm colours: player [0-9]+'s, our V has no style" 10
pause 3 # settle: the arms out
aim_at_partner ours tandem-peer
shot arm-tint-scene
mark
cmd test tint 255 16776960
expect 'test tint: [1-9][0-9]* parts with a brand.s plates, [1-9][0-9]* shown' 5
pause 2 # settle: the material loaded
shot arm-tint-own
mark
cmd test tint 16711680 16777215
expect 'test tint: [1-9][0-9]* parts with a brand.s plates, [1-9][0-9]* shown' 5
pause 2 # settle: the material loaded
shot arm-tint-back
# The control: the same way, by the parameters every material of its kind has.
mark
cmd test tint 255 -1
pause 1 # settle: the black mask loaded
cmd test tint 255 -1
expect 'test tint: 2 parts with a brand.s plates, 2 shown' 5
pause 2 # settle: the material loaded
shot arm-tint-one
# By the pixels, not by our own lines (12-27: "2 shown", and nothing changed).
seen=$(share scene "$magenta") control=$(share one "$magenta") tinted=$(share own "$magenta") now=$(share own "$blue")
note "magenta: $seen in the scene's pair, $tinted in the material's own, $control in the control; blue in its own: $now"
[ "$seen" -ge 3 ] || fail "no magenta plates to begin with ($seen): nothing to compare"
[ "$control" -le $((seen / 3)) ] || fail "the control changed nothing ($control magenta, $seen before): a material of ours is not drawn"
[ "$tinted" -le $((seen / 3)) ] && [ "$now" -ge 3 ] || fail "the control is drawn, the material's own pair is not ($tinted magenta, $now blue): the shader does not read it"
pkill -x tandem-peer || true
expect 'marker: player [0-9]+ removed' 45
reject 'arm tint: .*off'
reject 'watchdog: game thread silent'
