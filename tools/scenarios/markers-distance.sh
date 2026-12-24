# A player's world marker keeps its distance in metres, near (the nameplate's name), far (the marker's name before it), with nameplates off and always, on a marker made again for a player who came back, and in kilometres past 1 km (read back from the widgets and the shots: never "{0, number, 0}M", never off the true distance)
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
ensure host
# What each display holds, read back from its widgets after each shot
# (Markers.reds DistanceReport and the world label's probe): never the raw
# format, and never off the true distance by more than max(5 m, 5 %).
probe() {
  cmd markers distance
  pause 2 # settle: time-based: the world label's probe runs 1.5 s after the report (Markers.reds m_probeUntil)
}
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
# Near: 3 m in front, in the nameplate's range: the distance alone.
peer join "$address" --mode front --body female
expect 'joined \(player [0-9]+' 20
expect 'marker: player [0-9]+ \(.*\) on the puppet, slot .*, registered true' 30
pause 3 # settle: the screenshot shows the new marker and nameplate
shot markers-near
probe
# Nameplates off: no name anywhere, the distance alone.
cmd coop set nameplates off
expect 'setting: nameplates = off' 10
pause 2 # settle: the screenshot shows the nameplates as set
shot markers-near-plates-off
probe
cmd coop set nameplates near
expect 'setting: nameplates = near' 10
# Far, 40 m ahead (the test field faces +Y), out of the nameplate's range:
# the name before the distance. The player leaves and comes back: a marker
# made again, maybe on the pooled controller of the last one.
pkill -x tandem-peer || true
expect 'marker: player [0-9]+ removed' 45
peer join "$address" --mode mirror --offset 0,40,0 --body female
expect 'joined \(player [0-9]+' 20
expect 'marker: player [0-9]+ \(.*\) on the puppet, slot .*, registered true' 30
pause 3 # settle: the screenshot shows the new marker and nameplate
shot markers-far
probe
# Two Vs standing still: the label is ours each frame all the same.
expect "markers distance: player [0-9]+'s world label \".* [0-9]+M\" = [0-9]+ m shown" 5
# Always: the nameplate at any distance, so the marker's distance alone.
cmd coop set nameplates always
expect 'setting: nameplates = always' 10
pause 2 # settle: the screenshot shows the nameplates as set
shot markers-far-plates-always
probe
cmd coop set nameplates near
expect 'setting: nameplates = near' 10
pause 2 # settle: the screenshot shows the nameplates as set
shot markers-far-again
probe
cmd markers
expect 'markers: player [0-9]+ \(.*\) on the puppet at ' 10
# Past a kilometre: kilometres, as the game writes a quest's.
pkill -x tandem-peer || true
expect 'marker: player [0-9]+ removed' 45
peer join "$address" --mode mirror --offset 0,1500,0 --body female
expect 'joined \(player [0-9]+' 20
expect 'marker: player [0-9]+ \(.*\) on the puppet, slot .*, registered true' 30
pause 3 # settle: the screenshot shows the new marker and nameplate
shot markers-km
probe
note "labels read: $(since | grep -cE "markers distance: player [0-9]+'s world label" || true)"
reject 'markers distance: .*"[^"]*\{0'
reject "markers distance: player [0-9]+'s world label .* m shown, true .*: off"
reject 'markers distance: player [0-9]+: .* m shown off'
reject 'watchdog: game thread silent'
