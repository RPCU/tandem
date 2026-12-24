# Two games, on an instance's own saves: the seat behind a bike's rider is in no save: the bike saved without it (pillion = off), with it, while the partner sits there and after the session name the seat the same number of times; no save is made while our V sits behind a rider
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# vehicles.md, "On the back of a bike". The game's own autosave, asked by
# `vehicle pillion save` (a test game only), read by tools/save-names.py.
# The host instance's saves are copied aside first and put back at the end
# (a run that fails leaves the copy beside them: saves.before-pillion).
case "$instance:$dir" in
main:*) fail "this scenario saves: on an instance only (two-instances.md)" ;;
*/tandem-instances/*) ;;
*) fail "not an instance's game: $dir" ;;
esac
prefix="$(dirname "$dir")/compatdata/pfx/drive_c/users/steamuser/Saved Games/CD Projekt Red"
saves="$prefix/Cyberpunk 2077"
kept="$prefix/saves.before-pillion"
remote "[ -d '$saves' ] && [ ! -e '$kept' ] && cp -a '$saves' '$kept'" ||
  fail "the instance's saves could not be copied aside ($saves; a copy left by a failed run?)"
mkdir -p "$out"
# save_now NAME: the autosave asked for now, brought here as NAME.sav. Asked
# again while the game refuses (our V getting on, a session just left): 40 s at
# most, the last answer names the locks.
save_now() {
  local name=$1 stamp newest='' asked=$SECONDS
  stamp=$(remote "date +%s")
  while :; do
    mark
    cmd vehicle pillion save
    pause 1 # its answer
    if since | has 'vehicle pillion save: asked true' || ((SECONDS - asked > 40)); then break; fi
    pause 2 # a lock of a moment
  done
  expect 'vehicle pillion save: asked true, saving refused false' 10
  for _ in $(seq 20); do
    newest=$(remote "find '$saves' -name sav.dat -newermt '@$stamp' -printf '%T@ %p\n' | sort -rn | head -1 | cut -d' ' -f2-")
    [ -n "$newest" ] && break
    pause 1 # the game writes the save; no line says when it is whole
  done
  [ -n "$newest" ] || fail "the game wrote no save for $name"
  pause 3 # its last bytes
  remote "cat '$newest'" >"$out/$name.sav"
}
counts() {
  python3 tools/save-names.py "$out/$1.sav" --name seat_back_left --name TandemPillion >"$out/$1.names" ||
    fail "$1.sav was not read whole: $(tail -1 "$out/$1.names")"
  sed -n 's/^  //p' "$out/$1.names" | tr '\n' ';'
}
# our_bike: our own bike called, and our V at its bars. Never by the pilot
# (take_car): a game it played in saves nothing until it ends.
our_bike() {
  cmd garage bike sportbike1_vehicle
  expect 'garage: our bike [^ ]+ called' 10
  await_value bike '~' '^-?[0-9]' 30 summons ours
  cmd vehicle pillion solo own
  expect 'vehicle pillion solo own: Vehicle' 5
  await_value vstate = 1 20 vstate
  await_value seat '~' ' seat_front_left ' 10 mounted
}
# The bike as the game made it.
ensure host saves=on pillion=off
our_bike
save_now without
# The same with the seat, before and while the partner sits on it.
ensure host saves=on
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
cmd god on
pcmd god on
our_bike
await_pvalue rider '~' ' seat_front_left ' 30 mounted player 1
save_now with
query here position
pat "$(awk '{ print $1 + 1.6, $2 - 0.4, $3, 90 }' <<<"$here")"
pcmd vehicle pillion
await_value behind '~' ' seat_back_left ' 20 mounted player "$pid"
save_now ridden
# The partner's V, behind a rider: its own game refuses to save.
pcmd vehicle pillion save
expect_partner 'vehicle pillion save: asked false, saving refused true .*our V behind a rider true' 10
pgame pilot run tools/pilot/routines/leave-car.pilot >"$out/pilot-partner-off.log" 2>&1 ||
  fail "the partner did not get off: $(tail -2 "$out/pilot-partner-off.log" | tr '\n' ' ')"
# The session over, the bike still there: the save the player goes on with.
cmd coop leave
expect 'pillion: [^ ]+ is the game.s own again' 10
expect 'coop: left the session' 10
save_now after
without=$(counts without)
with=$(counts with)
ridden=$(counts ridden)
after=$(counts after)
note "without the seat: $without"
note "with it: $with"
note "the partner on it: $ridden"
note "after the session: $after"
expect_value "$with" = "$without"
expect_value "$ridden" = "$without"
expect_value "$after" = "$without"
cmd god off
pcmd god off
$game stop >/dev/null
# The copy back in its place first; only then the test's own saves go.
remote "[ -d '$kept' ] && mv '$saves' '$kept.done' && mv '$kept' '$saves' && rm -rf '$kept.done'" || fail "the instance's saves were not put back: they are in $kept"
