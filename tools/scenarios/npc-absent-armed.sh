# As a host: an armed NPC held back the old way (is it still drawn, solid, a target?), then put out of our V's way (unseen, no collision, no target), five times on and off, a minute, and deleted that way: no crash
# shellcheck shell=bash disable=SC2317,SC2154
# needs the pilot
# TandemVisibility.Absent on NPCs that hold a weapon: HideIrreversibly on one
# took the game down a moment later (research npcs.md §13.154), and Absent had
# only ever run on the other players' puppets. Run it first, on its own,
# before what relies on it (ledger-group).
# Part 1 judges the old way, it fails nothing: read its notes and compare
# npc-absent-armed-old with -before (the same gangers drawn, or none).
# To look at after part 2: -gone shows no ganger nor a gun in the air, -back
# shows them again.
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --body female
expect 'joined \(player [0-9]+' 20
at test-field
cmd god on
cmd npc hostile
expect 'npc hostile: now hostile' 20
mark
cmd npc hostile
expect 'npc hostile: now hostile' 20
pause 6 # settle: their weapons drawn (no line says so)
mkdir -p "$out"
# looked: the nearest of them, as `absent look` says it, in $seen.
looked() {
  mark
  cmd absent look
  expect 'visibility: test: at .* our V.s view' 5
  seen=$(since | grep -aoE 'visibility: test: at .*' | tail -1)
}
# spot_pilots NAME: the pilot's two routines for the spot of $seen: the view on
# it, then shots at it and a walk that ends on the very spot (a body with its
# collision stops our V 0.7 m off).
spot_pilots() {
  local x y z aim
  read -r x y z <<<"$(sed -E 's/.*: at ([-0-9.]+) ([-0-9.]+) ([-0-9.]+),.*/\1 \2 \3/' <<<"$seen")"
  aim=$(awk -v z="$z" 'BEGIN { print z + 1.3 }')
  cat >"$out/$1-aim.pilot" <<PILOT
limit 90
needs veh == 0
act equip weapon
until weapon == 1 timeout 6
walk $x $y within 6 pace walk timeout 40
act look $x $y $aim 4
wait 1
PILOT
  cat >"$out/$1-through.pilot" <<PILOT
limit 60
needs veh == 0
repeat 5
  act look $x $y $aim 1
  trigger rt 1 0.25
  wait 0.6
end
walk $x $y within 0.3 pace walk timeout 15
PILOT
}
shot npc-absent-armed-before

# Part 1: the old way.
mark
cmd absent old
expect 'visibility: test: absent old: [1-9][0-9]* armed npc' 5
pause 3 # settle: a fade would be over
looked
spot_pilots old
pilot "$out/old-aim.pilot"
looked
shot npc-absent-armed-old
note "the old way, looked at: $seen"
if $game pilot run "$out/old-through.pilot" >"$out/old-through.log" 2>&1; then
  note "the old way: our V walks through it"
else
  note "the old way: our V does not reach its spot ($(tail -1 "$out/old-through.log"))"
fi
looked
note "the old way, shot at: $seen"

# Part 2: out of the way. Two others, as the first may be hurt.
cmd absent off
cmd npc hostile clear
pause 3 # settle: deleted
at test-field
mark
cmd npc hostile
expect 'npc hostile: now hostile' 20
mark
cmd npc hostile
expect 'npc hostile: now hostile' 20
pause 6 # settle: their weapons drawn
for _ in 1 2 3 4 5; do
  mark
  cmd absent on
  expect 'visibility: test: absent on: [1-9][0-9]* armed npc' 5
  pause 3 # settle: a crash of this kind came within a second or two
  mark
  cmd absent off
  expect 'visibility: test: absent off: [1-9][0-9]* armed npc' 5
  pause 2 # settle: seen, and fighting again
done
shot npc-absent-armed-back
cmd absent on
pause 2 # settle: the switches taken
looked
spot_pilots gone
pilot "$out/gone-aim.pilot"
looked
shot npc-absent-armed-gone
note "out of the way, looked at: $seen"
has -aE 'health 100[.0]*, our V.s view does not find it, nothing on' <<<"$seen" || fail "out of the way, yet: $seen"
pilot "$out/gone-through.pilot"
looked
note "out of the way, shot at and walked through: $seen"
has -aE 'health 100[.0]*,' <<<"$seen" || fail "shot at out of the way, it is hurt: $seen"
pause 60 # settle: a minute that way, no crash
# Deleted while out of the way.
cmd npc hostile clear
pause 5 # settle: a crash of this kind came within a second or two
query alive world
note "deleted out of the way: world $alive"
cmd god off
reject 'watchdog: game thread silent'
