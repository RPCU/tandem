# As a guest in the host's world with an earlier session's record waiting for another V: the new session's record is a file of its own, the earlier one kept untouched and said; killed and started again, our V takes only its own record
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c)
# docs/architecture/progression.md, "The records waiting". A guest's game
# crashed in a session, the player loaded another save (that record held),
# then joined another session: the new session's record never takes the
# waiting one's file (it did: one vrecord.txt, written over at the join,
# that session's gains lost for good). The other V's record is planted here
# (vrecord-1.txt, a baseline no V of ours has). Unattended: every check is
# read from the log and the files.
ensure join host_world=on
files="'$dir/red4ext/plugins/tandem/'"
planted="tandem-vrecord 2\nsession 1\napplied 0\nbase money 1\nnow money 1000\nend\n"
remote "printf '$planted' > ${files}vrecord-1.txt"
# Read at the load: not this V's, it waits.
allow_fallback "v record held"
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
expect 'home: the co-op record on disk is not this V' 30
# An entry of our story whose people stand near us waits until they stream out.
allow_fallback "host entry"
mark
peer host --mode front --body male
expect 'in the session as player' 30
expect 'home: in the host.s world; our V.s record begins' 20
expect 'home: 1 earlier co-op record\(s\) still wait for the save each came from' 5
expect 'coop notice: .*\[HostWorld-Waiting\]' 5
# This session's record is on disk within 5 s; the planted one as it was.
pause 6
count=$(remote "ls ${files}vrecord-*.txt | wc -l" || true)
expect_value "${count%$'\r'}" = "2"
kept=$(remote "grep -c '^now money 1000\$' ${files}vrecord-1.txt" || true)
expect_value "${kept%$'\r'}" = "1"
# The crash: our V's own record given at the next load, the planted one
# still waiting beside it.
$game stop >/dev/null
pkill -x tandem-peer
mark
ensure join host_world=on
expect 'home: a co-op record of our V waits on disk' 120
expect 'home: our V.s co-op gains are given and saved' 120
reject 'home: the co-op record on disk is not this V'
kept=$(remote "grep -c '^now money 1000\$' ${files}vrecord-1.txt" || true)
expect_value "${kept%$'\r'}" = "1"
reject 'watchdog: game thread silent'
# The co-op menu's "set aside" (its popup's Yes): the planted record renamed
# aside, kept on disk, no longer read; none waits.
query aside vitem aside
expect_value "$aside" = 1
expect 'home: vrecord-1.txt set aside by the player' 10
query left vitem waiting
expect_value "$left" = 0
moved=$(remote "ls ${files}aside-vrecord-1.txt | wc -l" || true)
expect_value "${moved%$'\r'}" = "1"
remote "rm -f ${files}aside-vrecord-1.txt ${files}aside-vrecord-1.txt.bak"
remote "rm -f ${files}vrecord-1.txt"
