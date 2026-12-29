# The test reset under a game screen a scenario left open: a shard's text, then a real tutorial popup, each closed by it, the world running and no popup drawn after
# shellcheck shell=bash disable=SC2154
# (By hand, for the one that began this: a SmartFrame's gallery open on V's
# screen, then `tools/game.sh test-reset`.)
ensure host
left=0
# reset_closes NAME: the reset asked now closes it, by its name, and is ready.
# Its lines are read from the log itself, from the mark on: `since`, and so
# expect and reject, leave the test reset's own lines out (2026-12-27: both
# screens closed, and none of it seen). test-reset comes back once it is
# ready: they are all said by then.
reset_closes() {
  local said
  $game test-reset >/dev/null || fail "the reset under the $1"
  said=$(log_rest "$dir/$mark_file" "$mark_line" | grep -a 'test reset: ' || true)
  grep -E "test reset: a game screen left open is closed \(.*$1" <<<"$said" ||
    fail "the reset closed no $1: $said"
  grep -E 'test reset: ready \(' <<<"$said" || fail "the reset is not ready: $said"
  ! grep -F "the game's popups said nothing" <<<"$said" || fail "the game's popup manager gave no answer"
  left=$((left + 1))
}
mark
cmd time screen shard
expect 'time: a shard.s text asked for' 5
pause 2 # settle: the popup up before the reset; no line says a widget of the game's is drawn
shot shard-open
reset_closes shard
pause 1 # settle: its closing animation
shot shard-closed
mark
cmd time tutorial onscreens/tutorials_new/vehicle_buying
expect 'time: test tutorial asked for as its quest node does' 5
await_value popup '~' '^shown' 15 popup
reset_closes tutorial
await_value popup = hidden 5 popup
happened "$left" 'game screens left open and closed by the test reset'
