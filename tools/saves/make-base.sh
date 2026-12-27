# Makes the save "field": the game's own New Game, straight to Phantom Liberty, no co-op, V brought to the test field at noon (docs/architecture/saves-library.md)
# shellcheck shell=bash disable=SC2154
# TANDEM_SCENARIO_DIR=tools/saves tools/scenario.sh make-base make-rest
# To look at: save-field.png (V on foot at the test field, no quest call, no
# popup, no tutorial).
source tools/saves/keep.bash
ensure off saves=on
# None of the instance's own saves in sight: what is saved below is alone.
saves empty
cmd exit menu anyway
expect 'campaign: reading the metadata of 0 save' 40
menu_up
cmd coop newgame
expect 'coop: main menu: a plain new game, no session' 10
NEW_GAME_START=expansion DIFFICULTY=normal LIFEPATH=nomad BODY=male new_game 'a plain new game'
mark
loaded 'script\] playing' 900
# The start's own scene, its calls and its popups (C, 46, closes one), until V
# is free: 10 min at most.
free=''
for _ in $(seq 1 60); do
  if $game test-reset >"$out/reset.log" 2>&1; then
    free=1
    break
  fi
  note "not free yet: $(tail -1 "$out/reset.log" | cut -c1-140)"
  $game key 46 >/dev/null 2>&1 || true
  sleep 5
done
[ -n "$free" ] || fail "V is not free 10 min after the start"
world_runs ours
at test-field
cmd test make hour 12
expect 'test make: hour 12' 5
# (settle: a call the start owes comes within the minute; the reset takes it)
pause 60
$game test-reset >"$out/reset.log" 2>&1 || fail "V is held again: $(tail -1 "$out/reset.log")"
at test-field
query eddies money
note "eddies: $eddies"
keep field
