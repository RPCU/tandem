# As a host: an armed NPC 5 m ahead of our V held back the old way (is it still drawn, solid, a target?), then put out of our V's way (unseen, no collision, no target), five times on and off, a minute, and deleted that way: no crash
# shellcheck shell=bash disable=SC2317,SC2154
# needs the pilot
# TandemVisibility.Absent on an NPC that holds a weapon: HideIrreversibly on
# one took the game down a moment later (research npcs.md §13.154), and Absent
# had only ever run on the other players' puppets. Run it first, on its own,
# before what relies on it (ledger-group).
# Four pictures from one spot, the ganger put 5 m ahead of our V, its brain
# off (fd43fbbdb's first run took whoever stood nearest: a passer-by on a
# landing, behind a stair): -before (it stands there), -old (drawn still: the
# old way hides nothing; it judges that way and fails nothing), -gone (no
# ganger nor a gun in the air), -back (it stands there again).
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --body female
expect 'joined \(player [0-9]+' 20
cmd god on
mkdir -p "$out"
# ganger: a fresh one, armed, 5 m ahead of our V on the test field.
ganger() {
  cmd npc hostile clear
  pause 2 # settle: the one before deleted
  at test-field
  mark
  cmd npc hostile
  expect 'npc hostile: now hostile' 20
  pause 6 # settle: its weapon drawn (no line says so)
  at test-field
  absent near
  pause 2 # settle: put there, its pose come to rest
}
away=0
absent() {
  mark
  [ "$1" != on ] || away=$((away + 1))
  cmd absent "$1"
  expect "visibility: test: absent $1: 1 armed npc" 5
}
# looked: the ganger as `absent look` says it, in $seen.
looked() {
  mark
  cmd absent look
  expect 'visibility: test: at .* our V.s view' 5
  seen=$(since | grep -aoE 'visibility: test: at .*' | tail -1)
}
place() { grep -oE ' at [-0-9.]+ [-0-9.]+ [-0-9.]+' <<<"$seen"; }
# through NAME: the pilot shoots at the place of $seen, then walks onto it (a
# body with its collision stops our V 0.7 m off).
through() {
  local x y z aim
  read -r x y z <<<"$(place | sed 's/ at //')"
  aim=$(awk -v z="$z" 'BEGIN { print z + 1.3 }')
  cat >"$out/$1-through.pilot" <<PILOT
limit 90
needs veh == 0
act equip weapon
until weapon == 1 timeout 6
repeat 5
  act look $x $y $aim 1
  trigger rt 1 0.25
  wait 0.6
end
walk $x $y within 0.3 pace walk timeout 15
PILOT
  $game pilot run "$out/$1-through.pilot" >"$out/$1-through.log" 2>&1
}
cmd test give Items.Preset_Lexington_Default

# The old way.
ganger
looked
has -aE 'our V.s view finds it' <<<"$seen" || fail "the ganger 5 m ahead is not found by our V's view, so nothing here would prove anything: $seen"
shot npc-absent-armed-before
absent old
pause 3 # settle: a fade would be over
looked
shot npc-absent-armed-old
note "the old way: $seen"
if through old; then
  note "the old way: our V walks through it"
else
  note "the old way: our V does not reach its spot ($(grep -a 'FAIL' "$out/old-through.log" | tail -1))"
fi
looked
note "the old way, shot at: $seen"

# Out of the way.
ganger
absent on
pause 3 # settle: a crash of this kind came within a second or two
looked
shot npc-absent-armed-gone
note "out of the way: $seen"
has -aE 'health 100[.0]*, our V.s view does not find it, nothing on' <<<"$seen" || fail "out of the way, yet: $seen"
stood=$(place)
through gone || fail "our V did not shoot at its spot and walk onto it: $(grep -a 'FAIL' "$out/gone-through.log" | tail -1)"
looked
note "out of the way, shot at and walked through: $seen"
has -aE 'health 100[.0]*,' <<<"$seen" || fail "shot at out of the way, it is hurt: $seen"
# It stands there still: neither the shots nor the walk met an empty spot.
awk -v a="$stood" -v b="$(place)" 'BEGIN { split(a, p, " "); split(b, q, " "); exit !((p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2 + (p[4] - q[4]) ^ 2 < 0.25) }' ||
  fail "it did not stay on its spot (then$stood): $seen"
pause 60 # settle: a minute that way, no crash
for _ in 1 2 3 4 5; do
  absent off
  pause 2 # settle: seen, its brain on
  absent on
  pause 2 # settle: the switches taken
done
at test-field
absent off
absent near
pause 2 # settle: put there
looked
shot npc-absent-armed-back
note "back: $seen"
has -aE 'our V.s view finds it' <<<"$seen" || fail "back, yet our V's view does not find it: $seen"
# Deleted while out of the way.
absent on
pause 1 # settle: the switches taken
cmd npc hostile clear
pause 5 # settle: a crash of this kind came within a second or two
query alive world
note "deleted out of the way: world $alive"
# The same shots at one that stands there: they must hurt it, or "not hurt"
# above says nothing (shots that miss hurt nobody).
ganger
through seen || true # (its body stops our V short of its spot)
looked
note "shot at in sight: $seen"
hurt=$(awk -v h="$(grep -oE 'health [0-9.]+' <<<"$seen" | cut -d' ' -f2)" 'BEGIN { print (h != "" && h + 0 < 100) ? 1 : 0 }')
happened "$away" 'times an armed NPC was put out of the way'
happened "$hurt" 'armed NPC in sight hurt by the same shots'
cmd npc hostile clear
cmd god off
reject 'watchdog: game thread silent'
