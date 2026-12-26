# Two games, both V armed with different guns (ours a Lexington, the partner an Overture): each game's copy of the other holds the other's own gun, never its own V's; then the partner's gun alone, ours put away
# shellcheck shell=bash disable=SC2154
# needs two games
# 83d08e702: the cutscene body no longer copies our V's weapon slots.
ensure host
partner_join
query here position
read -r hx hy hz hyaw <<<"$here"
front=$(awk -v x="$hx" -v y="$hy" -v z="$hz" -v w="$hyaw" 'BEGIN { r = w * 3.14159265 / 180
  printf "%.2f %.2f %.2f %.1f\n", x - 2.5 * sin(r), y + 2.5 * cos(r), z, w + 180 }')
cmd god on
pcmd god on
mkdir -p "$out"
closeup() {
  shotpair "$1"
  magick "$out/$1.png" -gravity center -crop 40%x70%+0+0 +repage -resize 200% "$out/$1-close.png" || note "no close-up of $1"
}
pat "$front"
cmd test give Items.Preset_Lexington_Default
expect 'test give: Items.Preset_Lexington_Default given \(.*\), drawn' 10
pcmd test give Items.Preset_Overture_Default
expect_partner 'test give: Items.Preset_Overture_Default given \(.*\), drawn' 10
await_value ours_sees '~' '^Items.Preset_Overture_Default ' 15 held puppet
await_pvalue theirs_sees '~' '^Items.Preset_Lexington_Default ' 15 held puppet
pause 2 # settle: both guns drawn and streamed in before the pictures; no line says when
closeup pair-arms-guns-both
# Ours put away: the partner's screen shows our V empty-handed, ours still its gun
cmd test arms holster
await_pvalue theirs_sees '~' '^none ' 15 held puppet
query ours_sees held puppet
expect_value "$ours_sees" '~' '^Items.Preset_Overture_Default '
pause 1 # settle: the holster's animation; no line says when
closeup pair-arms-guns-partner-only
pcmd test arms holster
await_value ours_sees '~' '^none ' 15 held puppet
happened 1 "different guns on both games, each shown on the other's copy, and put away apart"
