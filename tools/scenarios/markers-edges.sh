# A partner's world marker held at each edge of the picture: the distance alone under its icon, whole, as the game's own quest marks (the icon alone while the party list says it); in the open its long name before the distance; a still of each
# shellcheck shell=bash disable=SC2317,SC2154
# markers-film (rc-041f, 2026-12-24): held at the right edge, "tandem-peer 2"
# ran out of the picture before its distance. Core's LabelNamed: no name on a
# mark the game holds, nor where the line does not fit.
ensure host
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
# A long name, 25 m ahead (the test field faces +Y), out of the nameplate's
# range: the marker's own label.
# (As long as a session lets a name be: 16 letters.)
name=Wilhelmina-Winte
peer join "$address" --mode mirror --offset 0,25,0 --body female --name "$name"
expect 'joined \(player [0-9]+' 20
expect 'marker: player [0-9]+ \(.*\) on the puppet, slot .*, registered true' 30
query here position
read -r hx hy hz _ <<<"$here"
mkdir -p "$out"
# look NAME DX DY DZ: our V looks at that point from where it stands.
look() {
  local at
  at=$(awk -v x="$hx" -v y="$hy" -v z="$hz" -v dx="$2" -v dy="$3" -v dz="$4" 'BEGIN { printf "%.2f %.2f %.2f", x + dx, y + dy, z + dz }')
  {
    echo 'limit 15'
    echo "optional face $at tolerance 6 timeout 6"
  } >"$out/look-$1.pilot"
  pilot "$out/look-$1.pilot"
  pause 1 # settle: the marker where the turned view puts it
}
edges=0
# held NAME: the still, and the label read back: a distance, no name.
held() {
  mark
  shot "markers-edges-$1"
  cmd markers distance
  edges=$((edges + 1))
  expect "markers distance: player [0-9]+'s world label \"[0-9]+M\" = [0-9]+ m shown, .*: ok" 5
}
look open 0 25 1
mark
shot markers-edges-open
cmd markers distance
expect "markers distance: player [0-9]+'s world label \"$name +[0-9]+M\" = [0-9]+ m shown, .*: ok" 5
# Off to the right with the party list up, which says their arrow and
# distance: the icon alone (looked at in the still).
look right -30 4 1
mark
shot markers-edges-right-list
cmd markers distance
expect "markers distance: player [0-9]+'s world label .* m hidden, " 5
# Off to the upper left, beside the list, and to the lower left: the icon in
# its strip along the edge, the list right of it (the stills).
look left-up 30 4 -12
shot markers-edges-left-list-up
look left-down 30 4 14
shot markers-edges-left-list-down
# The list off: the distance under the icon, on each side.
cmd coop set party_hud off
expect 'setting: party_hud = off' 10
look right-bare -30 4 1
held right
look left 30 4 1
held left
look top 0 10 -14
held top
look bottom 0 10 18
held bottom
# Our own ping (20 s) held at the right edge: its distance under its icon, not
# nothing (looked at in the still: no line says what a ping's label holds).
look ping 6 20 -1
mark
cmd comms ping
expect 'comms: showing ping [0-9]+ of ' 5
look ping-right -30 4 1
shot markers-edges-ping
cmd coop set party_hud on
expect 'setting: party_hud = on' 10
look open-again 0 25 1
mark
cmd markers distance
expect "markers distance: player [0-9]+'s world label \"$name +[0-9]+M\" = [0-9]+ m shown, .*: ok" 5
happened "$edges" 'edges the partner was held at, the list off'
reject 'watchdog: game thread silent'
