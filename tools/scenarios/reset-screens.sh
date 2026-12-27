# The test reset under a game screen a scenario left open: a shard's text, then a real tutorial popup, each closed by it, the world running and no popup drawn after
# shellcheck shell=bash disable=SC2154
# (By hand, for the one that began this: a SmartFrame's gallery open on V's
# screen, then `tools/game.sh test-reset`.)
ensure host
left=0
# reset_closes NAME: the reset asked now closes it, by its name, and is ready.
reset_closes() {
  $game test-reset >/dev/null || fail "the reset under the $1"
  expect "test reset: a game screen left open is closed \(.*$1" 5
  expect 'test reset: ready \(' 5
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
reject 'test reset: .*popups said nothing'
happened "$left" 'game screens left open and closed by the test reset'
