# shellcheck shell=bash disable=SC2154 # ($instance, $dir: tools/scenario.sh's)
# What the recipes share (tools/saves/make-*.sh, run by tools/scenario.sh).
saves() { TANDEM_INSTANCE=$instance GAME_DIR=$dir tools/saves.sh "$@"; }
# keep NAME: V as it is now, saved by the game and taken into the library.
keep() {
  local before after=''
  cmd test choice
  expect 'test choice: 0 hub\(s\) up, no call' 10
  shot "save-$1"
  before=$(saves newest)
  mark
  cmd test make save
  expect 'test make: the save was written' 60
  for _ in $(seq 1 20); do
    after=$(saves newest)
    [ "$after" = "$before" ] || break
    sleep 0.5
  done
  [ "$after" != "$before" ] || fail "no new save in the instance's folder"
  saves take "$1" | sed 's/^/  /'
  # (This V is not the instance's own: tools/game.sh saves-end stops the game.)
  remote "cd '$dir'; echo '$1' \"\$(ls -t red4ext/logs/tandem-*.log | head -1)\" >../run/save-loaded"
}
