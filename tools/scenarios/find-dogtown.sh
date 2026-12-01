# (by hand) A standing spot inside Dogtown for the `dogtown` fixture: our V dropped on a grid south and south-west of Pacifica's fast-travel point, the first spot the district manager calls Dogtown kept in the spots file
# shellcheck shell=bash disable=SC2317,SC2154
# by hand
# strand-dogtown needs one when the save knows no Dogtown fast-travel point
# (fixture travel on the test save: 94 points, none in Dogtown, 2026-11-29).
# Each try: a teleport 120 m up there, the fall, `strand where`. God on.
# Each row from east to west: a drop that kills our V (god mode or not: the
# third try, 400 m west of the point, flatlined it on 2026-11-30, and the
# 33 after it ran on the death screen, the world paused) ends its row, the
# rest being farther out, and our save is loaded again for the next.
ensure host
cmd god on
cx=-1770.87 cy=-1947.13 found=''
for dy in 0 -200 -400 -600 -800 -1000; do
  for dx in 400 200 0 -200 -400 -600 -800 -1000; do
    x=$(awk -v c="$cx" -v d="$dx" 'BEGIN { print c + d }')
    y=$(awk -v c="$cy" -v d="$dy" 'BEGIN { print c + d }')
    # A drop from 120 m never says "teleport: settled" (its place is not
    # the one asked: 2026-11-30): the fall's end waited out instead.
    cmd teleport "$x $y 120"
    pause 8 # settle: the fall to whatever ground is there
    query h health
    if awk -v h="$h" 'BEGIN { exit !(h + 0 <= 0 && h != "none") }'; then
      note "$x $y: our V died there: the rest of the row skipped, our save loaded again"
      mark
      cmd test reload
      expect 'campaign: a world loaded' 120
      cmd god on
      break
    fi
    query w strand where
    if [[ $w == *"dogtown true"* ]]; then
      query p position
      found=$p
      break 2
    fi
  done
done
cmd god off
[ -n "$found" ] || fail "no spot of the grid is in Dogtown"
read -r fx fy fz _ <<<"$found"
mkdir -p "$cache"
{
  grep -v '^dogtown ' "$cache/spots.txt" 2>/dev/null || true
  echo "dogtown $fx $fy $fz"
} >"$cache/spots.txt.new" && mv "$cache/spots.txt.new" "$cache/spots.txt"
note "find-dogtown: Dogtown at $fx $fy $fz (DOGTOWN_AT; kept in $cache/spots.txt)"
