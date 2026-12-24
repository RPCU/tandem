# A co-op record whose gains our save holds already (the game ended between the save and the record's mark) is done with at the next read, never held and never given again; one of another V still waits, said once
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c)
# docs/architecture/progression.md, "Save progression" (the save says it
# took a session's record: two numbers saved with it). The record is
# planted (vrecord-4242.txt, session 4242, a baseline no V of ours has):
# held as another V's; then our save is said to have taken session 4242 (as
# the save written after the gains says, `vitem took`): the record is
# removed, nothing is given. Unattended: every check is read from the log
# and the files.
ensure join host_world=on
files="'$dir/red4ext/plugins/tandem/'"
planted="tandem-vrecord 4\nsession 1092\napplied 0\ngame 2.51\nbase money 1\nnow money 1000\nend\n"
remote "printf '$planted' > ${files}vrecord-4242.txt"
# Read at the load: not this V's, it waits.
allow_fallback "v record held"
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
expect 'home: the co-op record on disk is not this V' 30
expect 'coop notice: .*\[HostWorld-Held\]' 5
query money_before money
query stamps vitem stamps
expect_value "$stamps" '~' '^[0-9]+ [0-9]+$'
# Our save took it: done with at the next read.
mark
query waiting vitem took 4242
expect_value "$waiting" = "0"
expect 'home: vrecord-4242.txt is in this save already: done with' 5
count=$(remote "ls ${files} | grep -c '^vrecord-4242'" || true)
expect_value "${count%$'\r'}" = "0"
query money_after money
expect_value "$money_after" = "$money_before"
reject 'home: our V.s gains given'
reject 'watchdog: game thread silent'
# Our save's own stamps again for the next scenario (a test game never saves).
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60 # (till here it ends in a loading screen: a crash in it would pass)
