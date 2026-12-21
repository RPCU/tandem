# As hostworld-crash with the host's facts alone (host_entries = off): no story community entry switched, so a crash in the session is not theirs
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c)
# docs/architecture/story.md, "The host's world" ("Why a crash cannot touch
# the save"); progression.md, "The trip home", step 5. A crash writes
# nothing: in a session the guest never saves, so the save on disk is its
# own world. The record (vrecord-<stamp>.txt beside tandem.ini) is applied at the
# next load of that V. The overlay's crash (story.md, "The host's world":
# a read of 0xD1 at exe+0x22ca442 on a job thread, 2 of 5 runs on
# 2026-11-29) came while entries were switched off: this run sets the
# facts alone, and tells the entries' part from the facts'. Unattended:
# every check is read from the log.
ensure join host_world=on host_entries=off
expect_degraded "host entries"
mark
world_fact lock watson_prolog_lock
world_fact dogtown ep1_side_content
flip() { if [ "${1:-0}" = 0 ]; then echo 1; else echo 0; fi; }
wlock=$(flip "$lock")
wdogtown=$(flip "$dogtown")
peer host --mode front --body male --host-world "watson_prolog_lock=$wlock,ep1_side_content=$wdogtown"
expect 'in the session as player' 30
expect 'host world: the host.s world applies here now \(its facts; its story entries not' 20
pause 3
world_fact now_lock watson_prolog_lock
expect_value "$now_lock" = "$wlock"
# The record is on disk within 5 s of play in the host's world.
pause 6
# The game ran on in the host's world until here (a crash of its own before
# the kill was taken for the kill's, 2026-11-29 18:04 and 18:07).
reject 'watchdog: game thread silent'
# The crash: the process killed, nothing of it saved.
$game stop >/dev/null
pkill -x tandem-peer
# The crash left the session's record on disk (every 5 s in the host's
# world): none here is the session's write, not the next load's read.
records=$(remote "ls '$dir/red4ext/plugins/tandem/'vrecord-*.txt 2>/dev/null | wc -l" || true)
note "records on disk after the crash: ${records:-0}"
[ "${records:-0}" -gt 0 ] || fail "no vrecord-*.txt beside tandem.ini after the crash: the session wrote no record"
ensure join host_world=on host_entries=off
expect 'home: vrecord-[0-9]+\.txt waits for its V' 120
expect 'home: a co-op record of our V waits on disk' 120
expect 'home: our V.s co-op gains are given and saved' 120
world_fact back_lock watson_prolog_lock
world_fact back_dogtown ep1_side_content
expect_value "$back_lock" = "$lock"
expect_value "$back_dogtown" = "$dogtown"
reject 'home: the co-op record on disk is not this V'
reject 'watchdog: game thread silent'
