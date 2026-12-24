# As a guest in the host's world, the game killed mid-session: started again, its save loads exactly as before the join (the host's facts gone), and the V's record waiting on disk is given to it, its items as the session left them: an upgraded weapon of its own, a new gun upgraded, fitted and equipped, a crafting spec
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c)
# docs/architecture/story.md, "The host's world" ("Why a crash cannot touch
# the save"); progression.md, "The trip home", step 5. A crash writes
# nothing: in a session the guest never saves, so the save on disk is its
# own world. The record (vrecord-<stamp>.txt beside tandem.ini) is applied at the
# next load of that V. Unattended: every check is read from the log.
ensure join host_world=on
# Our V as our save has it: a test game never saves, so gains an earlier
# scenario gave live only in memory, the record's baseline would be taken
# after them, and the save loaded after the crash would not match it: held
# (b32, after a hostworld-leave that failed before its own reload).
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
# An entry of our story whose people stand near us waits until they stream out.
allow_fallback "host entry"
mark
world_fact lock watson_prolog_lock
world_fact dogtown ep1_side_content
flip() { if [ "${1:-0}" = 0 ]; then echo 1; else echo 0; fi; }
wlock=$(flip "$lock")
wdogtown=$(flip "$dogtown")
peer host --mode front --body male --host-world "watson_prolog_lock=$wlock,ep1_side_content=$wdogtown"
expect 'in the session as player' 30
expect 'host world: the host.s world applies here now' 20
pause 3
world_fact now_lock watson_prolog_lock
expect_value "$now_lock" = "$wlock"
# What the session makes of its items (hostworld-leave's: VRecordTest.reds).
query change vitem change
expect_value "$change" '~' '^[0-9]+ [0-9]+ [0-9]+ [0-9]+ [0-9]+$'
read -r old_num old_seed new_num new_seed spec_num <<<"$change"
expect 'test vitem: (the scope|a part) installed' 5
# The requests handled, then the record's 5 s write with its items' state
# (read a few a tick: a second write after it).
pause 14
query old_in vitem state "$old_num" "$old_seed"
query new_in vitem state "$new_num" "$new_seed"
query spec_in vitem spec "$spec_num"
expect_value "$old_in" '~' 'upgraded [1-9]'
expect_value "$new_in" '~' 'upgraded 2(\.0+)? .* parts [^ ]+=[^ ]+ .*slot [0-9]+:1$'
expect_value "$spec_in" = known
# The game ran on in the host's world until here (a crash of its own before
# the kill was taken for the kill's, 2026-11-29 18:04 and 18:07).
reject 'watchdog: game thread silent'
# The crash: the process killed, nothing of it saved.
$game stop >/dev/null
happened "$(if $game healthy >/dev/null 2>&1; then echo 0; else echo 1; fi)" 'game killed in the session, its gear changed there'
pkill -x tandem-peer
# The crash left the session's record on disk (every 5 s in the host's
# world): none here is the session's write, not the next load's read.
records=$(remote "ls '$dir/red4ext/plugins/tandem/'vrecord-*.txt 2>/dev/null | wc -l" || true)
note "records on disk after the crash: ${records:-0}"
[ "${records:-0}" -gt 0 ] || fail "no vrecord-*.txt beside tandem.ini after the crash: the session wrote no record"
ensure join host_world=on
expect 'home: vrecord-[0-9]+\.txt waits for its V' 120
expect 'home: a co-op record of our V waits on disk' 120
expect 'home: our V.s gains and items are as the session left them' 120
expect 'home: our V.s co-op gains are given and saved' 120
query old_back vitem state "$old_num" "$old_seed"
query new_back vitem state "$new_num" "$new_seed"
query spec_back vitem spec "$spec_num"
expect_value "$old_back" = "$old_in"
expect_value "$new_back" = "$new_in"
expect_value "$spec_back" = known
world_fact back_lock watson_prolog_lock
world_fact back_dogtown ep1_side_content
expect_value "$back_lock" = "$lock"
expect_value "$back_dogtown" = "$dogtown"
reject 'home: the co-op record on disk is not this V'
reject 'watchdog: game thread silent'
# Our V as our save has it again for the next scenario: a test game never
# saves, so the items given at home live only in memory.
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60 # (till here it ends in a loading screen: a crash in it would pass)
