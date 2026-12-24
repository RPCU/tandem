# As a guest in the host's world, the game killed mid-session and started again with the host still there: the session's gains are given to our V before the host's world applies, the session is played with them, its record goes on with the first one's, and the trip home gives both sessions' gains once
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c)
# docs/architecture/progression.md, "Save progression" (a join gives what
# waits first; one record carries both sessions home). Before: the join took
# the session at once, the waiting record was never given, the session was
# played without the first one's gains, and the trip home gave only the
# newest record (the first session's gains lost for good). A test game
# never saves (saves = off): the trip home's save is counted as written.
# Unattended: every check is read from the log and the files.
ensure join host_world=on
# Our V as our save has it (hostworld-crash).
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
# An entry of our story whose people stand near us waits until they stream out.
allow_fallback "host entry"
files="'$dir/red4ext/plugins/tandem/'"
mark
peer host --mode front --body male
expect 'in the session as player' 30
expect 'home: in the host.s world; our V.s record begins' 20
query money_before money
query cash vitem cash 777
# The record's 5 s write.
pause 8
query money_in money
expect_changed "$money_before" "$money_in" +777
reject 'watchdog: game thread silent'
# The crash: the game alone killed; the host stays.
$game stop >/dev/null
mark
ensure join host_world=on
expect 'home: a co-op record of our V waits on disk' 120
expect 'in the session as player' 120
# Given first (the host's world waits for it), then the session.
expect 'home: our V.s gains given' 60
expect 'home: our V.s gains and items are as the session left them' 30
expect 'home: in the host.s world; our V.s record goes on from the last session' 30
expect 'coop notice: .*\[HostWorld-Carried\]' 5
reject 'home: in the host.s world; our V.s record begins'
reject 'home: the co-op record on disk is not this V'
query money_carried money
expect_value "$money_carried" = "$money_in"
# One record, the same file: never a second beside it.
count=$(remote "ls ${files}vrecord-*.txt | wc -l" || true)
expect_value "${count%$'\r'}" = "1"
# The second session earns too; home by the same save: both, once.
query cash vitem cash 100
pause 8
mark
pkill -x tandem-peer
expect 'session ended' 60
expect 'save: home: loading our own save' 30
expect 'home: a co-op record of our V waits on disk' 120
expect 'home: our V.s co-op gains are given and saved' 120
query money_back money
expect_changed "$money_in" "$money_back" +100
reject 'home: the co-op record on disk is not this V'
reject 'watchdog: game thread silent'
# Our V as our save has it again for the next scenario (hostworld-leave).
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60 # (till here it ends in a loading screen: a crash in it would pass)
