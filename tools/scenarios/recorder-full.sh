# The recorder, solo, recorder_full: the story, a time effect, a device, a drop and a fast travel recorded as a host's game sends them, no co-op side effect
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instance a)
ensure off recorder=on recorder_full=on recorder_segment_minutes=10 campaign=closed
log_file=$(remote "cd '$dir'; ls -t red4ext/logs/tandem-*.log | head -1")
remote "cd '$dir'; grep -q 'tandem: solo, passive .*recorder on (full)' '$log_file'" || fail "no 'solo, passive ... recorder on (full)' startup line"
expect 'recorder: recording solo play' 30
expect 'story: recording solo play' 15
expect 'devices: recording [0-9]+ around us \(solo\)' 15
moved teleport "${DEVICES_AT:-home}"
cmd device goto door
expect 'devices: at door [0-9a-f]+ [A-Za-z]+: ' 10
cmd device close door
pause 3 # settle: the close reported before the open
mark
cmd device open door
expect 'devices: open [0-9a-f]+ [A-Za-z]+ at ' 5
expect 'devices: [0-9a-f]+ [A-Za-z]+ is now [a-z]+, [a-z+]*open' 10
cmd loot drop Items.FirstAidWhiffV0
expect 'loot: we dropped [0-9]+ stack\(s\) .*: recorded, token [0-9]+' 10
expect 'loot drop: Items.FirstAidWhiffV0 x1, shared false' 5
cmd time test 0.25 2
expect 'time: our abilities 1 ' 10
expect 'time: test dilation over' 10
cmd travel
expect 'travel: fast travel to .* under way' 10
expect 'travel: arrived at .*, recorded the offer to join \(offer [0-9]+\)' 90
cmd recorder cut
# One segment since the start (10 min): the journal's snapshot is in it.
expect 'recorder: segment .* closed, .* fast travel.* loot quest' 15
note "index: $(remote "tail -1 '$dir/red4ext/plugins/tandem/recordings/auto/index.jsonl'" | cut -c1-220)"
reject 'session: starting|hosting on UDP|joining |in the session as|own crowd off|own quests frozen|pause: world paused|story: hosting|revive: |puppet for player|recorder: off for this run|turned for every V here'
if remote "ss -Hlun 'sport = :$game_port' | grep -q ."; then fail "something listens on UDP $game_port"; fi
reject '\[error|watchdog: game thread silent'
