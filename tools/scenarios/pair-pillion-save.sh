# Two games, on an instance's own saves: the seat behind a bike's rider is in no save: the bike saved without it (pillion = off), with it, while the partner sits there and after the session name the seat the same number of times; no save is made while our V sits behind a rider
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# vehicles.md, "On the back of a bike". The game's own quick save, asked by
# `vehicle pillion save` (a test game only), read by tools/save-names.py.
# The host instance's saves are copied aside first (saves.before-pillion) and
# put back on every way out; a copy a killed run left is put back first.
case "$instance:$dir" in
main:*) fail "this scenario saves: on an instance only (two-instances.md)" ;;
*/tandem-instances/*) ;;
*) fail "not an instance's game: $dir" ;;
esac
prefix="$(dirname "$dir")/compatdata/pfx/drive_c/users/steamuser/Saved Games/CD Projekt Red"
saves="$prefix/Cyberpunk 2077"
kept="$prefix/saves.before-pillion"
# saves_back: the copy in its place, whole; the test's own saves go only then.
# (The game stopped first: it writes there.) Nothing kept: nothing to do.
saves_back() {
  remote "[ -d '$kept' ]" || return 0
  $game stop >/dev/null || true
  remote "mv '$saves' '$kept.done' && mv '$kept' '$saves' && rm -rf '$kept.done'" || {
    echo "  the instance's saves were not put back: they are in $kept"
    return 1
  }
  echo "  the instance's saves are as they were"
}
saves_back || fail "the copy a run before left could not be put back"
# (The harness's own trap goes with it: tools/scenario.sh.)
trap 'saves_back || true; phase_report; early_stop; mirrors_stop; relay_stop' EXIT
remote "[ -d '$saves' ] && cp -aT '$saves' '$kept.part' && mv '$kept.part' '$kept'" ||
  fail "the instance's saves could not be copied aside ($saves)"
mkdir -p "$out"
# save_now NAME: a quick save asked for now, brought here as NAME.sav. Asked
# again while the game refuses (our V getting on, a session just left): 40 s at
# most, the last answer names the locks. Then the game's own word, that it was
# written, is waited for; the save folder's new files are noted either way.
save_now() {
  local name=$1 stamp new newest asked=$SECONDS answer='' waited
  stamp=$(remote "date +%s")
  while :; do
    mark
    cmd vehicle pillion save
    pause 1 # its answer
    if since | has 'vehicle pillion save: asked true' || ((SECONDS - asked > 40)); then break; fi
    pause 2 # a lock of a moment
  done
  expect 'vehicle pillion save: asked true, saving refused false' 10
  waited=$SECONDS
  while ((SECONDS - waited < 90)); do
    answer=$(since | grep -aoE 'the game says the save (was written|failed) .*' | tail -1 || true)
    [ -z "$answer" ] || break
    pause 1 # the game writes the save
  done
  new=$(remote "find '$saves' -type f -newermt '@$stamp' -printf '%T@ %s %P\n' | sort -rn")
  note "$name: ${answer:-no word from the game in 90 s}, $((SECONDS - waited)) s after it was asked; new files: $(tr '\n' ';' <<<"${new:-none}")"
  [[ $answer == *'was written'* ]] || fail "the game wrote no save for $name: ${answer:-no word from it in 90 s}"
  newest=$(sed -n 's/^[^ ]* [^ ]* \(.*sav\.dat\)$/\1/p' <<<"$new" | head -1)
  [ -n "$newest" ] || fail "the game says $name was written, but no sav.dat is new in $saves"
  remote "cat '$saves/$newest'" >"$out/$name.sav"
  # (Whole, under its own name, for tools/no-tandem-check.sh to load: SAVE.)
  mkdir -p "$out/$name-save"
  remote "tar -C '$saves' -cf - '$(dirname "$newest")'" | tar -C "$out/$name-save" -xf -
}
# Who sits where is in every save, the street's passengers too; the game drops
# each whose body the save does not have as it loads it, the partner's puppet
# among them (research vehicles.md §13.495): those are noted, not counted.
counts() {
  python3 tools/save-names.py "$out/$1.sav" --name seat_back_left --name TandemPillion --mounts >"$out/$1.names" ||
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
  # (A bike this V does not own is lent for the test, and no save is made
  # while one is: these saves are put back.)
  cmd garage lent saved
  expect 'garage: saves may hold ' 5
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
pat "$(awk '{ print $1 + 2.0, $2 - 0.4, $3, 90 }' <<<"$here")"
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
note "with the partner on it, dropped at a load: $(grep '^# seat_back_left' "$out/ridden.names")"
note "loaded with and without tandem: SAVE=$(dirname "$(find "$out/ridden-save" -name sav.dat)") EXPECT='^ride .* in seat_front_left behind nobody' tools/no-tandem-check.sh"
expect_value "$with" = "$without"
expect_value "$ridden" = "$without"
expect_value "$after" = "$without"
cmd god off
pcmd god off
saves_back || fail "the instance's saves were not put back"
