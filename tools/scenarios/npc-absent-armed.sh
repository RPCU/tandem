# As a host: an armed NPC 5 m from our V held back the old way (is it still drawn, solid, a target?), then put out of our V's way (unseen, no collision, no target), five times on and off, a minute, and deleted that way: no crash
# shellcheck shell=bash disable=SC2317,SC2154
# needs the pilot
# TandemVisibility.Absent on an NPC that holds a weapon: HideIrreversibly on
# one took the game down a moment later (research npcs.md §13.154), and Absent
# had only ever run on the other players' puppets. Run it first, on its own,
# before what relies on it (ledger-group).
# Four pictures of a ganger whose brain is off, our V 5 m from it, facing it
# (the ganger stays where it fought: a teleport moves no NPC, 5e65ceb9e's run;
# fd43fbbdb's took a passer-by behind a stair): -before (it stands there), -old (drawn still: the
# old way hides nothing; it judges that way and fails nothing), of a second
# one -gone-before and -gone (no ganger nor a gun in the air), and -back (it
# stands there again).
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --body female
expect 'joined \(player [0-9]+' 20
cmd god on
mkdir -p "$out"
seen=''
bad=''
# ganger: a fresh one, armed, its brain off, our V 5 m from it where its view
# finds it: three spawned at most, each looked at from every side with ground.
ganger() {
  local _
  for _ in 1 2 3; do
    cmd absent clear
    cmd npc hostile clear
    pause 2 # settle: the one before deleted
    at test-field
    mark
    cmd npc hostile
    expect 'npc hostile: now hostile' 20
    pause 6 # settle: its weapon drawn (no line says so)
    absent near
    pause 3 # settle: its last step and shot over
    stand && return 0
    note "this ganger is found from no side: another"
  done
  fail "no ganger of three is found by our V's view from 5 m, so nothing here would prove anything: $seen"
}
# stand: our V 5 m from the ganger, the view on it, from the first side where
# it is found ($seen); 1: from none.
stand() {
  local x y z side=0 line
  while ((side < 12)); do
    mark
    cmd absent stand "$side"
    expect 'visibility: test: absent stand: (our V to |no open ground)' 5
    line=$(since | grep -a 'absent stand: our V to ' | tail -1)
    [ -n "$line" ] || return 1
    read -r x y z side <<<"$(sed -E 's/.* from it at ([-0-9.]+) ([-0-9.]+) ([-0-9.]+), try ([0-9]+).*/\1 \2 \3 \4/' <<<"$line")"
    pause 2 # settle: our V there
    # The view on it, at a height that a crouched one has too.
    cat >"$out/aim.pilot" <<PILOT
limit 20
act look $x $y $(awk -v z="$z" 'BEGIN { print z + 0.9 }') 3
wait 2
PILOT
    pilot "$out/aim.pilot"
    looked
    has -aE 'our V.s view finds it' <<<"$seen" && return 0
    side=$((side + 1))
  done
  return 1
}
absent() {
  mark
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
  aim=$(awk -v z="$z" 'BEGIN { print z + 0.9 }')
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
# (npc-absent-twin: a partner's copy of an NPC mostly stands on the spot of our
# own, held back, 3 mm apart in pair-crowd-night's lists, 2026-12-23. Hidden
# the old way ours kept its hit shapes there: whether it took our V's rounds
# from the visible one is measured; it fails on the new way alone. Its first
# run, 2026-12-24: the old way took 5 of 9 hits, the new way none of 6.)
# volley NAME: ten rounds at the spot of $seen; $took "HIDDEN TWIN ROUNDS".
volley() {
  local x y z aim before after
  read -r x y z <<<"$(place | sed 's/ at //')"
  aim=$(awk -v z="$z" 'BEGIN { print z + 0.9 }')
  # A whole magazine first. (One that runs out in the volley is reloaded by
  # itself, and the count is lost; the pilot's reload does nothing here:
  # its first two runs, 2026-12-24. So it is emptied into the sky.)
  hits
  for _ in 1 2 3; do
    [ "$rounds" -lt 12 ] || break
    cat >"$out/volley.pilot" <<PILOT
limit 60
needs veh == 0
act equip weapon
until weapon == 1 timeout 6
repeat $((rounds + 2))
  act look $x $y $(awk -v z="$z" 'BEGIN { print z + 40 }') 1
  trigger rt 1 0.08
  wait 0.4
end
wait 4
PILOT
    pilot "$out/volley.pilot"
    hits
  done
  [ "$rounds" -ge 12 ] || fail "our V's magazine does not fill: $line"
  cat >"$out/volley.pilot" <<PILOT
limit 20
needs veh == 0
act equip weapon
until weapon == 1 timeout 6
act look $x $y $aim 1
wait 0.6
PILOT
  pilot "$out/volley.pilot"
  hits
  before=$rounds
  cat >"$out/volley.pilot" <<PILOT
limit 60
needs veh == 0
repeat 10
  act look $x $y $aim 1
  trigger rt 1 0.08
  wait 0.5
end
PILOT
  pilot "$out/volley.pilot"
  pause 1 # settle: the last hit through its pipeline
  hits
  after=$rounds
  [ "$after" -lt "$before" ] || fail "$1: no verdict, the magazine was refilled in the volley ($before, then $after rounds): $line"
  took="$on_it $on_twin $((before - after))"
  note "$1: $on_it hit(s) on the hidden one, $on_twin on the visible one, of $((before - after)) round(s) ($line)"
}
# hits: what each took since the last time, and the rounds left.
hits() {
  mark
  cmd absent hits
  expect 'visibility: test: hits: ' 5
  line=$(since | grep -aoE 'hits: .*' | tail -1)
  read -r on_it on_twin rounds <<<"$(sed -E 's/hits: ([0-9]+) on it, ([0-9]+) on its twin .*, ([0-9]+) round.*/\1 \2 \3/' <<<"$line")"
}
twin() {
  mark
  cmd absent twin
  expect 'visibility: test: twin at .* m from it' 20
  note "$(since | grep -aoE 'twin at .* m from it' | tail -1)"
  pause 1 # settle: its time stopped
}

# passes LINE: the car went over its spot, no slower there, and it is unhurt,
# not hit, where it was.
passes() {
  awk '{ near = $4; for (i = 1; i < NF; i++) { if ($i == "m/s") into = $(i - 1); if ($i == "at" && $(i + 2) == "lowest,") low = $(i - 1); if ($i == "hit(s),") n = $(i - 1); if ($i == "health") h = $(i + 1) + 0; if ($i == "from" && $(i + 1) == "its") moved = $(i - 2) }
    exit !(NF && near < 1.2 && into > 0.5 && low > into * 0.8 && n == 0 && h > 99 && moved < 0.3) }' <<<"$1"
}

if [ -n "${absent_twin:-}" ]; then
  # Nobody else there: what ten rounds do.
  ganger
  absent still
  volley "one alone"
  # The control: its time stopped, on the spot aimed at, it takes them all, or
  # nothing below would say anything. What misses here by itself is allowed below.
  read -r on_it on_twin fired <<<"$took"
  astray=$((fired - on_it))
  [ "$fired" -ge 8 ] && [ "$astray" -le 1 ] || fail "the control: one alone took $on_it of $fired round(s), so a volley here says nothing: $line"
  happened "$on_it" "round(s) of a volley reached one alone on the spot"
  # The old way.
  ganger
  absent old
  twin
  volley "the old way"
  read -r on_it on_twin fired <<<"$took"
  [ "$((on_it + on_twin))" -ge "$((fired - astray))" ] || note "the old way: $((fired - on_it - on_twin)) round(s) reached neither"
  # Out of the way.
  ganger
  absent on
  twin
  shot npc-absent-twin
  volley "out of the way"
  read -r on_it on_twin fired <<<"$took"
  [ "$on_it" = 0 ] || bad+="; $on_it of $fired round(s) hit the one out of the way"
  [ "$on_twin" -ge "$((fired - astray))" ] || bad+="; only $on_twin of $fired round(s) reached the visible one ($astray went astray at one alone)"
  cmd absent clear
  cmd god off
  reject 'watchdog: game thread silent'
  happened "$fired" "round(s) fired at one standing on the spot of one out of the way"
  # Our V's car over one out of the way, at a walk and at speed: neither
  # stopped nor slowed, the body where it was and unhurt, no star. On the
  # raised road of jumps-street, where nobody walks (on the test field's
  # street real people were hit too, 2026-12-24: a star there said nothing).
  # Soft: it is the staging's word too.
  at jumps-street
  take_car
  target=$(spot jumps-street | awk '{ a = $4 * atan2(1, 1) / 45; printf "%.1f %.1f", $1 - 300 * sin(a), $2 + 300 * cos(a) }')
  for speed in 3 14; do
    query wanted_before wanted
    query here position
    # On the line it drives, far enough to be at that speed; past it, the end.
    read -r road past < <(awk -v h="$here" -v t="$target" -v v="$speed" 'BEGIN { split(h, p, " "); split(t, q, " "); dx = q[1] - p[1]; dy = q[2] - p[2]; d = sqrt(dx * dx + dy * dy); m = v < 5 ? 15 : 60; e = m + 6 * v; printf "%.2f,%.2f,%.2f %.1f,%.1f\n", p[1] + dx / d * m, p[2] + dy / d * m, p[3], p[1] + dx / d * e, p[2] + dy / d * e }')
    mark
    cmd absent road "${road//,/ }"
    expect 'visibility: test: one on the road, out of the way' 20
    cat >"$out/past-$speed.pilot" <<PILOT
limit 90
needs veh == 1
calibrate steer
drive ${past/,/ } within 6 speed $speed timeout 40
optional until speed < 1 timeout 10
PILOT
    $game pilot run "$out/past-$speed.pilot" >"$out/past-$speed.log" 2>&1 || note "the drive: $(tail -1 "$out/past-$speed.log")"
    pause 4 # settle: a crime told comes to a star within a second or two
    past=$(since | grep -aoE 'car past it: .*' | tail -1)
    query wanted_after wanted
    people=$(since | grep -acE 'says (trigger )?(pedestrian_hit|vo_any_damage_hit)' || true)
    note "over one out of the way at $speed m/s: ${past:-the car did not come past it}; wanted $wanted_before, then $wanted_after; $people cry(ies) of somebody hit"
    passes "$past" || soft miss "at $speed m/s: the car did not go over one out of the way as over nothing: ${past:-not past it}"
    [ "$wanted_after" = "$wanted_before" ] || soft miss "at $speed m/s: a star, wanted $wanted_before, then $wanted_after ($people cry(ies) of somebody hit)"
    cmd absent clear
  done
  [ -z "$bad" ] || fail "${bad#; }"
  return 0
fi

# The old way.
ganger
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

# acts: how the ganger is 5 s after a look, without orders and its brain off:
# "still" in $acts, or what it did (its shots, steps, its state 2: combat).
acts() {
  local a b
  looked
  a=$(place)
  pause 5 # settle: five seconds of what it does by itself
  looked
  b=$(place)
  acts=$(sed -E 's/.*(state [0-9]+, [0-9]+ shot\(s\) since).*/\1/' <<<"$seen")
  acts+=", $(awk -v a="$a" -v b="$b" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.2f", sqrt((p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2 + (p[4] - q[4]) ^ 2) }') m moved"
  if has -E 'state [013-9][0-9]*, 0 shot\(s\) since, 0\.[01]' <<<"$acts"; then acts="still ($acts)"; fi
}

# Out of the way. (What is wrong is gathered, and fails at the end: each step
# tells something.)
ganger
acts
note "its brain off alone, no orders: $acts"
stand || fail "the ganger is found from no side again: $seen"
shot npc-absent-armed-gone-before
absent on
pause 3 # settle: a crash of this kind came within a second or two
looked
shot npc-absent-armed-gone
note "out of the way: $seen"
has -aE 'nothing on' <<<"$seen" || bad+="; parts still on: $seen"
if has -aE 'our V.s view finds it' <<<"$seen"; then
  bad+="; our V's view finds it"
  mark
  cmd absent probe
  expect 'visibility: test: probe done: ' 90
  while read -r line; do note "$line"; done < <(since | grep -aoE 'probe(:| of| done:) .*' | tail -40)
fi
# (A bark is a scene: its time runs until that is over, 20 s at most.)
for _ in 1 2 3 4 5; do
  has -aE ', in a scene' <<<"$seen" || break
  pause 4 # settle: its scene over
  looked
done
acts
note "out of the way, what it does: $acts"
case $acts in still*) ;; *) bad+="; it acts out of the way: $acts" ;; esac
looked
stood=$(place)
through gone || bad+="; our V did not shoot at its spot and walk onto it: $(grep -a 'FAIL' "$out/gone-through.log" | tail -1)"
looked
note "out of the way, shot at and walked through: $seen"
has -aE 'health 100[.0]*,' <<<"$seen" || bad+="; shot at out of the way, it is hurt: $seen"
# It stands there still: neither the shots nor the walk met an empty spot.
awk -v a="$stood" -v b="$(place)" 'BEGIN { split(a, p, " "); split(b, q, " "); exit !((p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2 + (p[4] - q[4]) ^ 2 < 0.25) }' ||
  bad+="; it did not stay on its spot (then$stood): $seen"
pause 60 # settle: a minute that way, no crash
for _ in 1 2 3 4 5; do
  absent off
  pause 2 # settle: seen, its brain on
  absent on
  pause 2 # settle: the switches taken
done
absent off
absent near
pause 3 # settle: its last step and shot over
if stand; then
  shot npc-absent-armed-back
  note "back: $seen"
  has -aE 'its time stopped' <<<"$seen" && bad+="; back, its time still stopped: $seen"
  # Our V can hit it again: its shapes their own size.
  was=$(sed -E 's/.*health ([0-9.]+).*/\1/' <<<"$seen")
  through back || note "back, our V walks into it ($(grep -a 'FAIL' "$out/back-through.log" | tail -1))"
  looked
  awk -v a="$was" -v b="$(sed -E 's/.*health ([0-9.]+).*/\1/' <<<"$seen")" 'BEGIN { exit !(b < a) }' || bad+="; back, our V's shots do not hurt it (health $was before): $seen"
  note "back, shot at: $seen"
else
  bad+="; back, yet our V's view finds it from no side: $seen"
fi
# Deleted while out of the way.
absent on
pause 1 # settle: the switches taken
cmd absent clear
pause 5 # settle: a crash of this kind came within a second or two
query alive world
note "deleted out of the way: world $alive"
# The session ends while one is out of the way: it is back by itself.
ganger
absent on
pause 2 # settle: the switches taken
happened 1 "armed NPC out of the way looked at, shot at, walked through, shown again, deleted"
mark
cmd coop leave
expect 'visibility: the session is over, 1 npc\(s\) out of the way are back' 20
cmd god off
reject 'watchdog: game thread silent'
[ -z "$bad" ] || fail "${bad#; }"
