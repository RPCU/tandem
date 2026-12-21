# Two games: in a moment only the host's view shows (the test moment, as a tier 5 cutscene is), the guest watches through the host's camera stream, its picture the host's own (two screenshots compared), and it follows the host's view as it turns; its own eyes after
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# No castable tier 5 scene is known outside its quest (story-scene-play,
# §13.180): the host's test moment (story spectate on) stands in, said as
# one to watch (kStoryWatch) as a cutscene is. The pictures: the middle of
# each screen (the HUDs differ) compared by RMSE, 0 the same, 1 opposite.
ensure host
partner_join
mark
pmark
cmd story spectate on
expect 'spectate: test moment on' 5
expect_partner 'spectate: watching .*our V parked' 15
expect_partner 'spectate: watching through the host.s camera \(fov' 10
pause 3 # settle: the screenshots show the partner watching through our camera
shotpair proof-cutscene-1
mid() { magick "$1" -gravity center -crop 640x360+0+0 +repage -colorspace gray "$2"; }
rmse() {
  mid "$out/$1.png" "$out/$1-a.png" && mid "$out/$1-partner.png" "$out/$1-b.png" &&
    magick compare -metric RMSE "$out/$1-a.png" "$out/$1-b.png" null: 2>&1 | sed -E 's/.*\(([0-9.]+)\).*/\1/'
}
first=$(rmse proof-cutscene-1 || echo 1)
# Our view turns (our V a quarter turn where it stands): the stream follows.
at "$(spot test-field | awk '{ print $1, $2, $3, 90 }')"
pause 3 # settle: the screenshots show the turned view on both
shotpair proof-cutscene-2
second=$(rmse proof-cutscene-2 || echo 1)
note "the guest's picture against ours: RMSE $first, after a quarter turn $second"
expect_value "$first" '<' 0.2
expect_value "$second" '<' 0.2
cmd story spectate off
expect_partner 'spectate: our own (V|camera) again' 15
reject_partner 'spectate: the camera body has no camera component'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
