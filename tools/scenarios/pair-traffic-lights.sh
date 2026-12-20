# Two games at a crossing: every traffic light both games know shows the same colour on both (the host's: the area owner's), at three moments a light cycle apart
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instances a and c)
# needs two games
# traffic.md ("Traffic lights": the area owner's colours are the truth; a
# follower shows them the light's own way). `compare street`: each light
# both games know (tools/world-compare.py), its colour on each.
# Where: LIGHTS_AT (a fixture or "X Y Z" within 60 m of a crossing's
# lights), else the spot found last (the spots file), else the first
# fixture where a light of ours changes within 45 s (drake-ave had none,
# 2026-11-29).
# To look at: the same light red, then green, on both screens.
ensure host
lights_here() {
  local start=$SECONDS line
  while ((SECONDS - start < 45)); do
    mark
    cmd lights
    line=$(await 'lights: [0-9]+ of ours known' 5) || true
    if grep -qE 'within 60 m: [0-9]+ [0-9]+ m ' <<<"$line"; then return 0; fi
    sleep 5
  done
  return 1
}
places=()
[ -z "${LIGHTS_AT:-}" ] || places+=("$LIGHTS_AT")
saved=$(awk '$1 == "lights" { print $2, $3, $4 }' "$cache/spots.txt" 2>/dev/null | tail -1)
[ -z "$saved" ] || places+=("$saved")
while read -r place; do places+=("$place"); done < <(fixtures)
found=''
for place in "${places[@]}"; do
  note "lights: trying $place"
  at "$place" try || continue
  if lights_here; then
    found=$place
    break
  fi
done
[ -n "$found" ] || fail "no light of ours changed within 60 m of LIGHTS_AT, the last spot found or any fixture"
if [ "$found" != "${LIGHTS_AT:-}" ]; then
  mkdir -p "$cache"
  read -r lx ly lz _ < <(spot "$found" 2>/dev/null || echo "$found")
  {
    grep -v '^lights ' "$cache/spots.txt" 2>/dev/null || true
    echo "lights $lx $ly $lz"
  } >"$cache/spots.txt.new" && mv "$cache/spots.txt.new" "$cache/spots.txt"
fi
partner_join
cmd where
expect 'where: [-0-9.]+ ' 5
read -r x y z < <(since | grep -oE 'where: [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $2, $3, $4 }')
pat "$(awk -v x="$x" 'BEGIN { print x + 2.0 }') $y $z"
# A light cycle: each light has changed once (a light is known from its
# first change), the host's full set said every 5 s.
pause 40 # settle: a light cycle, for every light to have changed once (known from its first change), not just the first
mark
pmark
cmd lights
expect 'lights: [1-9][0-9]* of ours known, .*; within 60 m: [0-9]+ [0-9]+ m ' 10
pcmd lights
expect_partner 'lights: .*heard from our area owner, [1-9][0-9]* followed now' 10
compare street
shotpair pair-traffic-lights-1
pause 20 # settle: the second moment, a while after the first (the lights changed between)
compare street
pause 20 # settle: the third moment, a while after the second (the lights changed between)
compare street
shotpair pair-traffic-lights-3
reject_partner 'watchdog: game thread silent'
reject 'watchdog: game thread silent'
